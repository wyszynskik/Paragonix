import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

void main() => runApp(const ReceiptApp());
class ReceiptApp extends StatelessWidget {
  const ReceiptApp({super.key});
  @override Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'Paragony',
    theme: ThemeData(colorSchemeSeed: const Color(0xff286348), useMaterial3: true), home: const Home());
}
class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState()=>_HomeState(); }
class _HomeState extends State<Home> {
  final secure = const FlutterSecureStorage();
  final endpoint = TextEditingController(), token = TextEditingController();
  List<Map<String,dynamic>> jobs=[]; List<String> categories=[];
  late Directory dir; bool initialized=false, busy=false, configured=false;
  String notice='';
  @override void initState(){ super.initState(); init(); }
  @override void dispose(){endpoint.dispose();token.dispose();super.dispose();}
  Future<void> init() async {
    try {
      dir=Directory('${(await getApplicationDocumentsDirectory()).path}/paragony_kolejka');
      await dir.create(recursive:true);
      endpoint.text=await secure.read(key:'endpoint')??'';
      token.text=await secure.read(key:'token')??'';
      for(final entity in dir.listSync().whereType<File>()) {
        if (!entity.path.endsWith('.json')) continue;
        try {final v=jsonDecode(await entity.readAsString());if(v is Map<String,dynamic>)jobs.add(v);} catch (_) {notice='Nie udało się odczytać jednego elementu kolejki.';}
      }
      jobs.sort((a,b)=>('${b['created']}').compareTo('${a['created']}'));
      configured=endpoint.text.isNotEmpty && token.text.isNotEmpty;
    } catch (_) {notice='Nie udało się uruchomić pamięci aplikacji.';}
    if(mounted)setState(()=>initialized=true);
  }
  File meta(Map<String,dynamic> j)=>File('${dir.path}/${j['id']}.json');
  Future<void> persist(Map<String,dynamic> j) async {
    final f=meta(j), tmp=File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(j),flush:true); await tmp.rename(f.path);
  }
  Future<dynamic> request(String action, [Map<String,dynamic> data=const {}]) async {
    final uri=Uri.tryParse(endpoint.text.trim());
    if(uri==null || uri.scheme!='https' || uri.host!='script.google.com' || !uri.path.endsWith('/exec')) throw Exception('Podaj adres wdrożenia Apps Script kończący się na /exec.');
    // Apps Script ContentService zwraca redirect do jednorazowego wyniku.
    // Nigdy nie ponawiamy POST ani nie przekazujemy tokenu pod adres przekierowania.
    final client=http.Client();
    late http.Response response;
    try {
      final req=http.Request('POST',uri)..followRedirects=false;
      req.headers['Content-Type']='text/plain; charset=utf-8';
      req.body=jsonEncode({'action':action,'token':token.text.trim(),...data});
      response=await http.Response.fromStream(await client.send(req).timeout(const Duration(seconds:120))).timeout(const Duration(seconds:30));
      if(response.statusCode==302 || response.statusCode==303){
        final location=response.headers['location'];
        if(location==null)throw Exception('Brak adresu odpowiedzi Google.');
        final next=uri.resolve(location);
        if(next.scheme!='https' || next.host!='script.googleusercontent.com')throw Exception('Nieoczekiwane przekierowanie Google.');
        response=await client.get(next).timeout(const Duration(seconds:30));
      }
    } finally {client.close();}
    if(response.statusCode!=200) throw Exception('Błąd połączenia HTTP ${response.statusCode}.');
    final decoded=jsonDecode(response.body);
    if(decoded is! Map || decoded['ok']!=true) throw Exception(decoded is Map ? (decoded['error']??'Błąd serwera.') : 'Nieprawidłowa odpowiedź serwera.');
    return decoded;
  }
  String errorText(Object e){if(e is TimeoutException)return 'Przekroczono czas. Sprawdź połączenie i spróbuj ponownie.';if(e is SocketException)return 'Brak połączenia. Zdjęcie zostaje w kolejce.';return e.toString().replaceFirst('Exception: ','');}
  Future<void> config() async {
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Połączenie z arkuszem'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:endpoint,decoration:const InputDecoration(labelText:'Adres Apps Script /exec'),keyboardType:TextInputType.url),const SizedBox(height:12),TextField(controller:token,obscureText:true,decoration:const InputDecoration(labelText:'Prywatny token aplikacji')),const SizedBox(height:10),const Text('Nie wklejaj tutaj klucza OpenRouter. Token tworzysz osobno w Apps Script.',style:TextStyle(fontSize:12))])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Anuluj')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Zapisz'))]));
    if(ok!=true)return;
    final u=Uri.tryParse(endpoint.text.trim());
    if(u==null || u.scheme!='https'||u.host!='script.google.com'||!u.path.endsWith('/exec')||token.text.trim().length<32){setState(()=>notice='Podaj poprawny adres /exec i token o długości co najmniej 32 znaków.');return;}
    await secure.write(key:'endpoint',value:endpoint.text.trim());await secure.write(key:'token',value:token.text.trim());
    setState((){configured=true;categories=[];notice='Ustawienia zapisane. Dodaj zdjęcie paragonu.';});
  }
  Future<void> pick(ImageSource source) async {
    if(!configured){await config();if(!configured)return;}
    try {
      final image=await ImagePicker().pickImage(source:source,maxWidth:2200,maxHeight:2200,imageQuality:82);
      if(image==null)return;
      final bytes=await image.readAsBytes();
      if(bytes.length>7000000)throw Exception('Zdjęcie jest zbyt duże.');
      final id=const Uuid().v4(); final path='${dir.path}/$id.jpg';
      await File(path).writeAsBytes(bytes,flush:true);
      final job=<String,dynamic>{'id':id,'photo':path,'created':DateTime.now().toIso8601String(),'status':'queued'};
      try{await persist(job);} catch(_){await File(path).delete();rethrow;}
      setState((){jobs.insert(0,job);notice='Zdjęcie zapisane w kolejce na tym telefonie.';});
      await recognize(job);
    } catch(e){if(mounted)setState(()=>notice=errorText(e));}
  }
  Future<void> recognize(Map<String,dynamic> job) async {
    if(busy)return;
    setState((){busy=true;notice='Odczytywanie paragonu… To może potrwać.';});
    try {
      final photo=await File(job['photo'] as String).readAsBytes();
      final result=await request('recognize',{'photo':base64Encode(photo)});
      final data=Map<String,dynamic>.from(result['result'] as Map);
      data['items']=(data['items'] as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
      if(categories.isEmpty){final c=await request('categories');categories=List<String>.from(c['categories'] as List);}
      job['result']=data; job['status']='review'; await persist(job);
      if(mounted)setState(()=>notice=data['mode']=='ai'?'Odczyt AI gotowy. Sprawdź wszystkie pozycje.':'Użyto reguł zapasowych. Sprawdź szczególnie uważnie.');
    } catch(e){if(mounted)setState(()=>notice=errorText(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> save(Map<String,dynamic> job,Map<String,dynamic> data) async {
    setState((){busy=true;notice='Zapisywanie w arkuszu…';});
    try {
      // Zapis treści i tego samego ID przed wysłaniem pozwala bezpieczniej ponowić po utracie odpowiedzi.
      job['result']=data;job['status']='review';await persist(job);
      final res=await request('save',{'receipt':{'id':job['id'],...data}});
      // Jeśli potwierdzenie serwera dotarło, zdjęcie nie jest już potrzebne.
      final file=File(job['photo'] as String);if(await file.exists())await file.delete();
      final m=meta(job);if(await m.exists())await m.delete();jobs.remove(job);
      if(mounted)setState(()=>notice=res['alreadySaved']==true?'Ten paragon był już zapisany.':'Zapisano w arkuszu. Zdjęcie usunięto z kolejki.');
    } catch(e){if(mounted)setState(()=>notice='${errorText(e)} Sprawdź arkusz przed ponowieniem.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> review(Map<String,dynamic> job) async {
    if(categories.isEmpty){try{final r=await request('categories');categories=List<String>.from(r['categories'] as List);}catch(e){setState(()=>notice=errorText(e));return;}}
    if(!mounted)return;
    final result=Map<String,dynamic>.from(job['result'] as Map);
    final edited=await Navigator.of(context).push<Map<String,dynamic>>(MaterialPageRoute(builder:(_)=>ReviewPage(data:result,categories:categories)));
    if(edited!=null && mounted)await save(job,edited);
  }
  Future<void> remove(Map<String,dynamic> job) async {
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Usunąć zdjęcie z kolejki?'),content:const Text('Nie usuwa to danych, które mogły już zostać zapisane w arkuszu.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Anuluj')),TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Usuń'))]));
    if(yes!=true)return;try{final photo=File(job['photo'] as String);if(await photo.exists())await photo.delete();final m=meta(job);if(await m.exists())await m.delete();setState(()=>jobs.remove(job));}catch(e){setState(()=>notice=errorText(e));}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Paragony'),actions:[IconButton(onPressed:busy?null:config,icon:const Icon(Icons.settings_outlined),tooltip:'Ustawienia')]),body:!initialized?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(20),children:[Text('Dodaj paragon',style:Theme.of(context).textTheme.headlineMedium),const SizedBox(height:8),const Text('Zdjęcie trafi do kolejki. Po odczycie sprawdź dane i zapisz je w arkuszu.'),const SizedBox(height:20),FilledButton.icon(onPressed:busy?null:()=>pick(ImageSource.camera),icon:const Icon(Icons.photo_camera_outlined),label:const Text('Zrób zdjęcie')),OutlinedButton.icon(onPressed:busy?null:()=>pick(ImageSource.gallery),icon:const Icon(Icons.photo_library_outlined),label:const Text('Wybierz zdjęcie')),if(busy)const Padding(padding:EdgeInsets.all(16),child:LinearProgressIndicator()),if(notice.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:14),child:Text(notice)),const SizedBox(height:20),Text('Do zrobienia',style:Theme.of(context).textTheme.titleLarge),if(jobs.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:24),child:Text('Kolejka jest pusta.')),for(final job in jobs)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(job['status']=='review'?'Gotowy do sprawdzenia':'Zdjęcie oczekuje na odczyt',style:const TextStyle(fontWeight:FontWeight.bold)),Text('${job['created']}'.replaceFirst('T',' ').split('.').first),Wrap(spacing:8,children:[TextButton(onPressed:busy?null:()=>job['status']=='review'?review(job):recognize(job),child:Text(job['status']=='review'?'Sprawdź i zapisz':'Odczytaj')),TextButton(onPressed:busy?null:()=>remove(job),child:const Text('Usuń'))])]))),const SizedBox(height:24),const Text('Zdjęcia i dane zakupów trafiają do Google OCR; tekst może też trafić do OpenRouter i dostawcy modelu. Przed zapisem sprawdź kwoty.',style:TextStyle(fontSize:12,color:Colors.black54))]));
}

class ReviewPage extends StatefulWidget {
  final Map<String,dynamic> data; final List<String> categories;
  const ReviewPage({super.key,required this.data,required this.categories});
  @override State<ReviewPage> createState()=>_ReviewPageState();
}
class ItemEditor {
  final name=TextEditingController(), quantity=TextEditingController(), price=TextEditingController(), discount=TextEditingController();
  String category='Inne';
  ItemEditor(Map<String,dynamic> d,List<String> categories){
    name.text='${d['name']??''}';quantity.text='${d['quantity']??''}';price.text='${d['price']??''}';discount.text='${d['discount']??0}';
    category=categories.contains(d['category'])?'${d['category']}':'Inne';
  }
  void dispose(){name.dispose();quantity.dispose();price.dispose();discount.dispose();}
}
class _ReviewPageState extends State<ReviewPage> {
  final store=TextEditingController(),date=TextEditingController(),total=TextEditingController();
  final List<ItemEditor> items=[];String warning='';
  @override void initState(){super.initState();store.text='${widget.data['store']??''}';date.text='${widget.data['date']??''}';total.text='${widget.data['total']??''}';for(final i in widget.data['items'] as List){items.add(ItemEditor(Map<String,dynamic>.from(i as Map),widget.categories));}if(items.isEmpty)items.add(ItemEditor({},widget.categories));}
  @override void dispose(){store.dispose();date.dispose();total.dispose();for(final i in items){i.dispose();}super.dispose();}
  double? number(String s)=>double.tryParse(s.trim().replaceAll(',','.'));
  bool validDate(String s){if(!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s))return false;try{final d=DateTime.parse(s);return d.toIso8601String().substring(0,10)==s;}catch(_){return false;}}
  Future<void> finish() async {
    final t=number(total.text);if(store.text.trim().isEmpty||!validDate(date.text)||t==null||!t.isFinite||t<0||items.isEmpty){setState(()=>warning='Uzupełnij sklep, prawidłową datę RRRR-MM-DD, sumę oraz produkty.');return;}
    final out=<Map<String,dynamic>>[];double sum=0;
    for(final i in items){final q=number(i.quantity.text),p=number(i.price.text),d=number(i.discount.text);if(i.name.text.trim().isEmpty||q==null||p==null||d==null||!q.isFinite||!p.isFinite||!d.isFinite||q<=0||p<0||d<0||d>q*p+0.001){setState(()=>warning='Sprawdź nazwę, ilość, cenę jednostkową i rabat każdej pozycji.');return;}sum+=((q*p*100).round()/100)-d;out.add({'name':i.name.text.trim(),'quantity':q,'price':p,'discount':d,'category':i.category});}
    if((t-sum).abs()>0.011){final proceed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Różnica w sumie'),content:Text('Wartość produktów: ${sum.toStringAsFixed(2)} zł. Suma paragonu: ${t.toStringAsFixed(2)} zł. Sprawdź brakujące pozycje i rabaty.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Popraw')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Zapisz mimo różnicy'))]));if(proceed!=true)return;}
    if(mounted)Navigator.pop(context,{'store':store.text.trim(),'date':date.text,'total':t,'items':out});
  }
  Widget field(TextEditingController c,String label,{bool numeric=false})=>TextField(controller:c,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Sprawdź paragon')),body:ListView(padding:const EdgeInsets.all(16),children:[const Text('Odczyt może zawierać błędy. Porównaj wszystkie pozycje ze zdjęciem paragonu.'),const SizedBox(height:16),field(store,'Sklep'),const SizedBox(height:12),field(date,'Data: RRRR-MM-DD'),const SizedBox(height:12),field(total,'Suma paragonu (zł)',numeric:true),const SizedBox(height:20),for(int n=0;n<items.length;n++)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Row(children:[Expanded(child:Text('Produkt ${n+1}',style:const TextStyle(fontWeight:FontWeight.bold))),IconButton(onPressed:(){setState((){final i=items.removeAt(n);i.dispose();});},icon:const Icon(Icons.delete_outline),tooltip:'Usuń produkt')]),field(items[n].name,'Nazwa'),const SizedBox(height:10),Row(children:[Expanded(child:field(items[n].quantity,'Ilość',numeric:true)),const SizedBox(width:8),Expanded(child:field(items[n].price,'Cena za szt./kg',numeric:true))]),const SizedBox(height:10),field(items[n].discount,'Rabat pozycji (zł)',numeric:true),const SizedBox(height:10),DropdownButtonFormField<String>(value:widget.categories.contains(items[n].category)?items[n].category:widget.categories.first,decoration:const InputDecoration(labelText:'Kategoria',border:OutlineInputBorder()),items:widget.categories.map((c)=>DropdownMenuItem(value:c,child:Text(c,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>setState(()=>items[n].category=v??'Inne'))]))),TextButton.icon(onPressed:()=>setState(()=>items.add(ItemEditor({'quantity':1,'discount':0},widget.categories))),icon:const Icon(Icons.add),label:const Text('Dodaj produkt')),if(warning.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(warning,style:const TextStyle(color:Colors.red))),FilledButton(onPressed:finish,child:const Text('Zatwierdź i zapisz'))]));
}

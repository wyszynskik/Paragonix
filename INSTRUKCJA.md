# Paragony Mobile — projekt startowy (Android i iPhone)

To jest **kod źródłowy prototypu**, nie gotowy APK/IPA. W środowisku, w którym przygotowano paczkę, nie ma Flutter SDK ani Android SDK/Xcode, dlatego projekt nie został skompilowany ani uruchomiony na telefonie. Wymaga testów na Twoim koncie Google i prawdziwych urządzeniach. Przed użyciem do rzeczywistych finansów sprawdź testy opisane niżej.

Aplikacja korzysta z Twojego obecnego `Kod.gs`: `recognizeReceipt`, `getCategories` i `saveReceipt`. Nie nadpisuj istniejącego `Kod.gs`, `Index.html` ani Script Properties. Dodajesz wyłącznie nowy plik `MobileApi.gs` z paczki. Wcześniejsza wersja aplikacji webowej pozostaje dostępna.

## Jak działa prototyp

1. Zdjęcie jest wybierane z aparatu lub galerii i tymczasowo zapisywane w prywatnych plikach aplikacji wraz ze statusem i identyfikatorem zadania. Jest to **kolejka robocza**, nie docelowa baza paragonów. Pozostaje po zamknięciu aplikacji; w razie awarii albo braku internetu możesz wznowić odczyt ręcznie. Dane nie synchronizują się między telefonami do momentu ich zapisania w Google Sheets.
2. Po zrobieniu zdjęcia aplikacja próbuje je wysłać do Apps Script: Google OCR → ewentualnie OpenRouter AI → wynik do telefonu. Tekst paragonu może trafić do zewnętrznego dostawcy modelu; wcześniejsze maskowanie nie jest pełną anonimizacją. Po niepowodzeniu odczytu zdjęcie zostaje w kolejce. Aplikacja informuje, czy użyto AI czy reguł zapasowych.
3. Użytkownik sprawdza i zatwierdza dane. Każdy produkt trafia do osobnego wiersza. Ilość × cena jednostkowa − rabat = wartość pozycji. Różnica sum wywołuje ostrzeżenie i wymaga dodatkowego potwierdzenia. Odczyt może mimo to być niepoprawny; weryfikacja jest konieczna.
4. Po potwierdzonym zapisie do arkusza aplikacja usuwa lokalne zdjęcie i dane robocze. Backend próbuje usunąć tymczasowy dokument Google OCR; gdy to się nie uda, dokument może pozostać na Dysku. W arkuszu zostają dane produktów i metadane.
5. Jeśli zapis mógł się udać, ale potwierdzenie nie dotarło, ten sam element kolejki zachowuje ID; ponowienie tego samego zapisu na tę samą datę użyje istniejącego ID. **Nie zmieniaj daty i nie dodawaj ponownie zdjęcia jako nowego paragonu bez sprawdzenia arkusza** — ochrona przed duplikatami nie jest globalna ani pełna.

Odczyt i wysyłka NIE mają gwarancji działania po minimalizacji ani są ponawiane automatycznie w tle. W razie potrzeby wróć do aplikacji i naciśnij „Odczytaj”. Aplikacja nie implementuje jeszcze powiadomień, edycji zapisanej historii ani wykresów mobilnych; wykres w arkuszu pozostaje bez zmian.

## 1. Przygotowanie Apps Script

1. Zrób kopię arkusza i aktualnego projektu. Sprawdź, że w `Kod.gs` masz obecną działającą wersję z funkcjami `recognizeReceipt`, `getCategories` oraz `saveReceipt` (taką, którą ostatnio wkleiłeś). Usługa zaawansowana Google Drive API musi być włączona.
2. Dodaj w istniejącym projekcie **nowy plik skryptu** o nazwie `MobileApi` i wklej całą zawartość `backend/MobileApi.gs`. Nie twórz drugiej funkcji `doPost`, jeśli już masz własną; trzeba je wówczas połączyć. `doGet` i `Index.html` zostają bez zmian.
3. W ustawieniach projektu → właściwości skryptu dodaj `MOBILE_API_TOKEN` z długą losową wartością. To OSOBNY sekret, nie klucz OpenRouter. `SPREADSHEET_ID` i `OPENROUTER_API_KEY` pozostaw bez zmian. Nie zapisuj sekretu w kodzie, repozytorium ani wiadomościach. Ten sam sekret wpiszesz w ustawieniach aplikacji na obu telefonach.
4. Sekret można utworzyć lokalnie w PowerShell na Windows (nie udostępniaj wyniku):

```powershell
$b = New-Object byte[] 32
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
-join ($b | ForEach-Object { $_.ToString('x2') })
```

5. Zapisz projekt. Wdróż nową wersję przez Wdróż → Zarządzaj wdrożeniami → Edytuj → Nowa wersja → Wdróż. Potrzebny jest adres aplikacji internetowej `https://script.google.com/macros/s/.../exec`, nie ID projektu ani adres `/dev`. Wdrożenie musi działać jako właściciel i zezwalać na dostęp z aplikacji mobilnej; dla tego prostego prototypu może wymagać opcji „każdy”. Dostępne opcje zależą od rodzaju konta Google.

### Bezpieczeństwo — koniecznie przeczytaj

`doPost` sprawdza token, ale Twoje dotychczasowe `doGet` i `google.script.run` pozostają bez zmian. Jeżeli stare wdrożenie ma dostęp „każdy z linkiem”, sama znajomość adresu może nadal wystarczyć do odczytu/zapisu przez istniejącą aplikację. **Token nie zabezpiecza dotychczasowego interfejsu webowego.** Wspólny token można też skopiować z urządzenia lub udostępnić; aplikacja nie ma kont użytkowników, ograniczania prób ani mechanizmu unieważniania dla jednego telefonu. Wyciek tokenu umożliwia wywołania i zużywanie limitów. Osoba z uprawnieniami edycji projektu może odczytać Script Properties. Zachowaj link i token w tajemnicy; przy wycieku zmień token oraz ustaw go ponownie na obu telefonach, a link wdrożenia zabezpiecz lub zmień. Przed używaniem wrażliwych danych zalecamy osobne zaplecze z uwierzytelnianiem użytkowników i ograniczaniem prób. Nie publikuj projektu z sekretami.

## 2. Android na Windows — stworzenie projektu

1. Zainstaluj Flutter SDK, Android Studio z Android SDK oraz wtyczki Flutter i Dart do VS Code. W terminalu sprawdź `flutter doctor` i popraw wskazane problemy. Włącz programistyczne opcje telefonu i debugowanie USB, jeżeli chcesz testować na kablu.
2. Rozpakuj paczkę. W PowerShell przejdź do wybranego katalogu roboczego i utwórz nowy projekt (zastąp nazwę organizacji, jeśli chcesz):

```powershell
flutter create --platforms=android,ios --org pl.twojadomena paragony_mobile
```

3. Skopiuj z paczki `lib/main.dart` do nowego projektu `paragony_mobile/lib/main.dart`, nadpisując szablon. Skopiuj `pubspec.yaml` do katalogu projektu, nadpisując szablon. Jeśli Flutter zaproponuje nowsze wersje zależności, najpierw sprawdź zgodność. Plik `backend/MobileApi.gs` nie trafia do aplikacji Flutter — jest używany w Apps Script.
4. W `android/app/src/main/AndroidManifest.xml` dodaj wewnątrz `<manifest>` (przed `<application>`) uprawnienie:

```xml
<uses-permission android:name="android.permission.INTERNET" />
```

W istniejącym tagu `<application>` ustaw `android:allowBackup="false"`, aby ograniczyć backup lokalnych zdjęć i danych kolejki. Zweryfikuj ustawienia backupu na docelowej wersji Androida. Ustaw minimum Android SDK na 23 lub wyższe, zgodnie z wymaganiami aktualnych zależności.
5. W katalogu `paragony_mobile`:

```powershell
flutter pub get
flutter analyze
flutter devices
flutter run
```

Jeśli analiza lub kompilacja zwróci błąd, prześlij komunikat bez sekretów. Po udanych testach zbuduj APK:

```powershell
flutter build apk --release
```

Plik powstaje zwykle w `build/app/outputs/flutter-apk/app-release.apk`. Zainstaluj tylko na zaufanym telefonie. Domyślne podpisywanie szablonu nie jest odpowiednie do publicznej dystrybucji; przed publikacją skonfiguruj własny klucz podpisujący. Nie publikuj go.

## 3. iPhone bez własnego Maca

Flutter na Windows może przygotować kod, ale nie podpisze ani nie skompiluje iOS lokalnie bez macOS/Xcode. Możesz użyć zdalnego Maca albo usługi budowania na macOS, np. Codemagic. Wymaga to konfiguracji konta, repozytorium, podpisu i dystrybucji Apple. Przykładowo TestFlight wymaga Apple Developer Program (Apple podaje 99 USD rocznie, cena w lokalnej walucie może się różnić); zewnętrzni testerzy mogą wymagać przeglądu Apple. W usłudze chmurowej mogą wystąpić osobne limity lub opłaty. Przed uruchomieniem sprawdź aktualne warunki. Nie wysyłaj nikomu swojego hasła Apple lub plików kluczy.

Przed budowaniem iOS dodaj do `ios/Runner/Info.plist` wewnątrz głównego `<dict>`:

```xml
<key>NSCameraUsageDescription</key>
<string>Aplikacja używa aparatu do fotografowania paragonów.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Aplikacja umożliwia wybranie zdjęcia paragonu.</string>
```

Następnie skonfiguruj automatyczne podpisywanie i dystrybucję w wybranej usłudze z własnym kontem Apple. Sama paczka źródłowa nie jest gotowym plikiem IPA. Wymagania wtyczek, podpis oraz działanie aparatu i sieci trzeba sprawdzić na realnym iPhonie.

## 4. Konfiguracja i konieczne testy

1. Uruchom aplikację, kliknij koło zębate, wklej URL `/exec` oraz `MOBILE_API_TOKEN`. Klucz OpenRouter pozostaje wyłącznie w Script Properties, nie w aplikacji.
2. Na pustym/testowym arkuszu zrób zdjęcie paragonu testowego. Sprawdź odczyt, popraw dane i zapisz. Każdy produkt powinien pojawić się w swoim wierszu we właściwym miesiącu.
3. Dodaj zdjęcie bez internetu, zamknij aplikację, otwórz ją ponownie, przywróć internet i ręcznie naciśnij „Odczytaj”. Sprawdź też anulowanie, nieudaną odpowiedź i różnicę sum.
4. Zasymuluj brak potwierdzenia po zapisie i ponów **ten sam** element bez zmiany daty; sprawdź, że nie dodał się drugi raz. Sprawdź, że po sukcesie lokalne zdjęcie zniknęło. Powtórz na iPhonie. Bez tych testów nie zakładaj bezbłędnego działania.
5. Nie wprowadzaj danych produkcyjnych, dopóki testy na obu urządzeniach nie przebiegną poprawnie. Jeśli po zapisie nastąpi błąd, sprawdź arkusz przed powtórzeniem.

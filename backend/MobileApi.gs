/** Dodaj jako NOWY plik .gs do ISTNIEJĄCEGO projektu z Kod.gs użytkownika.
 * W Script Properties ustaw MOBILE_API_TOKEN = losowy sekret co najmniej 32 znaki.
 * Udostępnienie web app oznacza publiczny endpoint: zapoznaj się z INSTRUKCJA.md.
 */
function mobileResponse_(body) {
  return ContentService.createTextOutput(JSON.stringify(body)).setMimeType(ContentService.MimeType.JSON);
}
function mobileTokenValid_(actual, expected) {
  if (typeof actual !== 'string' || !expected || expected.length < 32 || actual.length > 512) return false;
  const a = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, actual, Utilities.Charset.UTF_8);
  const b = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, expected, Utilities.Charset.UTF_8);
  let diff = 0; for (let i=0;i<a.length;i++) diff |= a[i] ^ b[i];
  return diff === 0;
}
function doPost(e) {
  try {
    const raw = e && e.postData && e.postData.contents;
    if (!raw || raw.length > 10000000) return mobileResponse_({ok:false,error:'Nieprawidłowe lub zbyt duże żądanie.'});
    let body; try {body=JSON.parse(raw);} catch (_) {return mobileResponse_({ok:false,error:'Nieprawidłowe żądanie.'});}
    const secret=PropertiesService.getScriptProperties().getProperty('MOBILE_API_TOKEN');
    if (!mobileTokenValid_(body.token,secret)) return mobileResponse_({ok:false,error:'Brak dostępu. Sprawdź konfigurację.'});
    if (body.action === 'categories') return mobileResponse_({ok:true,categories:getCategories()});
    if (body.action === 'recognize') {
      const result=recognizeReceipt(body.photo);
      // Nie przechowujemy pełnego OCR w kolejce na telefonie ani w wynikach API.
      return mobileResponse_({ok:true,result:{date:result.date||'',store:result.store||'',total:result.total,items:result.items||[],mode:result.mode||'rules_error'}});
    }
    if (body.action === 'save') {
      const result=saveReceipt(body.receipt);
      return mobileResponse_({ok:true,alreadySaved:!!result.alreadySaved});
    }
    return mobileResponse_({ok:false,error:'Nieznana operacja.'});
  } catch (err) {
    console.error('MOBILE_API_ERROR');
    return mobileResponse_({ok:false,error:'Operacja nie powiodła się. Sprawdź wykonania Apps Script i spróbuj ponownie.'});
  }
}

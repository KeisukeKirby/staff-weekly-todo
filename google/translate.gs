// Weekly To-Do: free translation through the Google account that owns this script.
// 1. Run "setup" once. It creates and prints the key (WTODO_TR_KEY).
// 2. Deploy as a web app: execute as "Me", access "Anyone".

function setup() {
  var props = PropertiesService.getScriptProperties();
  if (!props.getProperty('KEY')) props.setProperty('KEY', (Utilities.getUuid() + Utilities.getUuid()).replace(/-/g, ''));
  console.log('WTODO_TR_KEY: ' + props.getProperty('KEY'));
}

// Prints sample translations only, never the key.
function sample() {
  console.log(one_({ from: 'en', html: 'Send the display plan to <span translate="no">Central Ladprao</span>' }, 'ja'));
  console.log(one_({ from: 'ja', html: '明日までに在庫を確認する' }, 'th'));
  console.log(one_({ from: 'th', html: 'โทรติดต่อกลับลูกค้าเรื่องไซส์รองเท้า' }, 'en'));
  console.log(one_({ from: 'en', html: 'Prepare <b>sales materials</b> for front-line staff.<br>Follow up with <span translate="no">OLENO</span> next week' }, 'ja'));
  console.log(one_({ from: 'th', html: 'ไป Set up Event ที่ร้านพาราไดซ์พาร์ค' }, 'ja'));
}

function doPost(e) {
  var b;
  try { b = JSON.parse(e.postData.contents); } catch (_) { return json_({ error: 'bad_request' }); }
  var key = PropertiesService.getScriptProperties().getProperty('KEY');
  if (!key || b.key !== key) return json_({ error: 'bad_key' });
  var out = [];
  try {
    b.items.forEach(function (x) { out.push(one_(x, b.to)); });
  } catch (err) {
    console.error(err);
    return json_({ html: out, error: /too many times|limit|quota/i.test(String(err)) ? 'daily_limit' : 'failed' });
  }
  return json_({ html: out });
}

function one_(x, to) { return LanguageApp.translate(x.html, x.from, to, { contentType: 'html' }); }

function json_(o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); }

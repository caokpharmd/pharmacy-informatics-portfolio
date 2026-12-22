var Note = require('../static_content/js/pha_vanc_note.js');

var passed = 0;
var failed = 0;

function check(name, cond, detail) {
  if (cond) {
    passed = passed + 1;
    console.log('PASS ' + name);
  } else {
    failed = failed + 1;
    console.log('FAIL ' + name + (detail ? ' - ' + detail : ''));
  }
}

var blocks = { blocks: [
  { h: 'Vancomycin' },
  { sub: 'Current prescribed antibiotics and days of therapy:' },
  { ul: [['Age', '65 years'], ['Note', 'a < b & c > "d" \'e\' ^caret^ \u2013dash\r\nline'], ['Path', 'C:\\temp {x}']] },
  { kv: [['Indication', '______'], ['Goal AUC24', '500 mg*h/L']] },
  { sub: 'Vancomycin Peak Level(s)' },
  { table: { head: ['Event Name', 'Event Result', 'Date/Time'], rows: [['Vancomycin Peak', { t: '21 mcg/mL Low', flag: true }, '09/30/2026 13:54']], widths: [0.4, 0.3, 0.3] } },
  { sub: 'Vancomycin Random Levels' },
  { table: { head: ['Event Name', 'Event Result', 'Date/Time'], rows: [] } },
  { table: { rows: [['Cr', '0.8 (OCT 01)', '1.1 (SEP 29)']], borders: false } },
  { gap: true },
  { sub: 'Assessment/Plan:' }
] };

var body = Note.buildBody(blocks);
check('heading bold underlined', body.indexOf('<p><b><u>Vancomycin</u></b></p>') === 0, body);
check('bullet row', body.indexOf('<li>Age: 65 years</li>') > 0);
check('XML escaped', body.indexOf('a &lt; b &amp; c &gt; &quot;d&quot; &#39;e&#39;') > 0, body);
check('no caret (breaks the CCL parameter)', body.indexOf('^') < 0);
check('no line breaks', !/[\r\n]/.test(body));
check('ASCII only', /^[\x20-\x7e]*$/.test(body));
check('non-ASCII replaced', body.indexOf('?dash') > 0, body);
check('inline labels', body.indexOf('<b>Indication:</b> ______') > 0, body);
check('table header and flagged cell', body.indexOf('<th align="left">Event Name</th>') > 0 &&
  body.indexOf('<span style="color:red">21 mcg/mL Low</span>') > 0, body);
check('empty table message', body.indexOf('<p>No qualifying data available.</p>') > 0);
check('no named HTML entities (XHTML)', !/&(?!amp;|lt;|gt;|quot;|#39;|#160;)/.test(body), body);

var rtf = Note.buildRtf(blocks);
check('rtf heading bold underlined', rtf.indexOf('\\pard\\b\\ul Vancomycin\\ul0\\b0\\par ') === 0, rtf);
check('rtf row bullet', rtf.indexOf('\\bullet  Age: 65 years\\par ') > 0, rtf);
check('rtf escapes backslash and braces', rtf.indexOf('C:\\\\temp \\{x\\}') > 0, rtf);
check('rtf has no header (CCL adds it)', rtf.indexOf('\\rtf1') < 0);
check('rtf no caret', rtf.indexOf('^') < 0);
check('rtf ASCII only, no line breaks', /^[\x20-\x7e]*$/.test(rtf));
check('rtf inline labels', rtf.indexOf('\\b Indication:\\b0  ______   \\b Goal AUC24:\\b0  500 mg*h/L\\par ') > 0, rtf);
check('rtf bordered table cells', rtf.indexOf('\\clbrdrt\\brdrs\\brdrw10') > 0 && rtf.indexOf('\\cellx3744') > 0 &&
  rtf.indexOf('\\cellx9360') > 0, rtf);
check('rtf header row bold', rtf.indexOf('\\pard\\intbl \\b Event Name\\b0 \\cell ') > 0, rtf);
check('rtf flagged cell red', rtf.indexOf('\\cf2 21 mcg/mL Low\\cf0 ') > 0, rtf);
check('rtf rows close', (rtf.match(/\\trowd/g) || []).length === (rtf.match(/\\row /g) || []).length &&
  (rtf.match(/\\trowd/g) || []).length === 3);
check('rtf empty table message', rtf.indexOf('No qualifying data available.\\par ') > 0);
check('rtf borderless lab table', rtf.indexOf('\\trowd\\trgaph70\\trleft0\\cellx3120\\cellx6240\\cellx9360 ') > 0, rtf);
check('rtf plan', rtf.indexOf('\\b Assessment/Plan:\\b0\\par ') > 0);
check('rtf braces balanced', (rtf.match(/(^|[^\\])\{/g) || []).length === (rtf.match(/(^|[^\\])\}/g) || []).length);

var r = Note.parseReply('\r\n{"STATUS":"S","MESSAGE":"","EVENT_ID":123456789.000000,"EVENT_CD":5.0,"SRV_MISSING":"","DOC_TEXT":"x"}\r\n');
check('reply status', r.status === 'S');
check('reply doc text', r.docText === 'x');
check('reply event id', r.eventId === 123456789);
r = Note.parseReply('{"REP":{"status":"f","message":"No current user","eventId":0}}');
check('reply wrapped root and lower case', r.status === 'F' && r.message === 'No current user' && r.eventId === 0);
r = Note.parseReply('');
check('empty reply is a failure', r.status === 'F' && r.message !== '');
r = Note.parseReply('{bad json');
check('bad reply is a failure', r.status === 'F');

check('clinical note params', Note.clinicalNoteParams({ personId: 8316243, encntrId: 12575702.0, windowTitle: 'Pharm|Note [x]' }, 2931065548.0) ===
  '8316243|12575702|[2931065548]|Pharm Note  x |7|CLINNOTES|0|CLINNOTES|0', Note.clinicalNoteParams({ personId: 8316243, encntrId: 12575702.0, windowTitle: 'Pharm|Note [x]' }, 2931065548.0));
check('not in PowerChart under node', Note.inPowerChart() === false);
check('save outside PowerChart fails cleanly', Note.save({ personId: 1, encntrId: 2 }, '<p>x</p>', 'SAVE').status === 'F');

console.log('\n' + passed + ' passed, ' + failed + ' failed');
if (failed) process.exit(1);

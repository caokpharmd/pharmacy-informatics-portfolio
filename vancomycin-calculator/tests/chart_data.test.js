var C = require('../static_content/js/pha_vanc_chart.js');

var passed = 0;
var failed = 0;

function show(x) {
  if (x === null) return 'null';
  if (x === undefined) return 'undefined';
  if (x instanceof Date) return 'Date(' + C.fmtDt(x) + ')';
  if (typeof x === 'object') return JSON.stringify(x);
  return String(x);
}

function check(name, cond, detail) {
  if (cond) {
    passed = passed + 1;
    console.log('PASS ' + name);
  } else {
    failed = failed + 1;
    console.log('FAIL ' + name + (detail ? ' - ' + detail : ''));
  }
}

function eq(name, actual, expected) {
  check(name, actual === expected, 'got ' + show(actual) + ' expected ' + show(expected));
}

function near(name, actual, expected, tol) {
  check(name, typeof actual === 'number' && Math.abs(actual - expected) <= tol, 'got ' + show(actual) + ' expected ' + show(expected));
}

function eqDt(name, d, str) {
  check(name, d instanceof Date && C.fmtDt(d) === str, 'got ' + show(d) + ' expected ' + str);
}

function hasNote(notes, needle) {
  var i;
  for (i = 0; i < notes.length; i++) {
    if (String(notes[i]).indexOf(needle) !== -1) return true;
  }
  return false;
}

function isArr(a) {
  return Object.prototype.toString.call(a) === '[object Array]';
}

/* ---------- fixtures ---------- */

function siteContext() {
  return {
    personId: 1,
    encntrId: 2,
    patientName: 'TEST, VANCOMYCIN',
    fin: '000000',
    statusMsg: '',
    birthDate: '03/15/1961',
    sex: 'MALE',
    heightVal: '175',
    heightUnits: 'cm',
    heightDt: '09/28/2026 13:25',
    weightVal: '72.575',
    weightUnits: 'kg',
    weightDt: '09/28/2026 13:25',
    scrCnt: 5,
    scr: [
      { resultVal: '0.4', units: 'mg/dL', dt: '10/01/2026 11:01' },
      { resultVal: '0.5', units: 'mg/dL', dt: '09/30/2026 06:50' },
      { resultVal: '0.5', units: 'mg/dL', dt: '09/29/2026 05:59' },
      { resultVal: '0.5', units: 'mg/dL', dt: '09/28/2026 19:25' },
      { resultVal: '0.5', units: 'mg/dL', dt: '09/28/2026 08:08' }
    ],
    levelCnt: 2,
    levels: [
      { levelType: 'PEAK', eventDisp: 'Vancomycin Peak', resultVal: '21', units: 'mcg/mL', dt: '09/30/2026 13:54' },
      { levelType: 'TROUGH', eventDisp: 'Vancomycin Trough', resultVal: '14', units: 'mcg/mL', dt: '09/30/2026 10:21' }
    ],
    adminCnt: 8,
    admins: [
      { orderId: 1001, startDt: '10/01/2026 10:35', endDt: '10/01/2026 12:35', dose: 1000, doseUnit: 'mg', route: 'IV Piggyback' },
      { orderId: 1001, startDt: '09/30/2026 23:27', endDt: '10/01/2026 01:27', dose: 1000, doseUnit: 'mg', route: 'IV Piggyback' },
      { orderId: 1001, startDt: '09/30/2026 10:29', endDt: '09/30/2026 12:29', dose: 1000, doseUnit: 'mg', route: 'IV Piggyback' },
      { orderId: 1001, startDt: '09/29/2026 22:44', endDt: '09/30/2026 00:44', dose: 1000, doseUnit: 'mg', route: 'IV Piggyback' },
      { orderId: 1001, startDt: '09/29/2026 10:44', endDt: '09/29/2026 12:44', dose: 1000, doseUnit: 'mg', route: 'IV Piggyback' },
      { orderId: 1001, startDt: '09/28/2026 22:04', endDt: '09/29/2026 00:04', dose: 1000, doseUnit: 'mg', route: 'IV Piggyback' },
      { orderId: 1001, startDt: '09/28/2026 10:57', endDt: '09/28/2026 12:57', dose: 1000, doseUnit: 'mg', route: 'IV Piggyback' },
      { orderId: 1000, startDt: '09/27/2026 22:36', endDt: '09/28/2026 00:36', dose: 1500, doseUnit: 'mg', route: 'IV Piggyback' }
    ],
    orderCnt: 1,
    orders: [
      {
        orderId: 1001,
        mnemonic: 'vancomycin/NaCl 0.9% Premix Galaxy bag',
        displayLine: 'Pneumonia, 1,000 mg = 200 mL, IV Piggyback, Injection, every 12 hr INT for 5 days, Administer over: 2 hr',
        origDt: '09/28/2026 10:00',
        strengthDose: 1000,
        strengthUnit: 'mg',
        freq: 'every 12 hr INT',
        infuseOver: 2,
        infuseUnit: 'hr',
        route: 'IV Piggyback'
      }
    ]
  };
}

function toSnake(o) {
  var out, k, s, i;
  if (isArr(o)) {
    out = [];
    for (i = 0; i < o.length; i++) out.push(toSnake(o[i]));
    return out;
  }
  if (o && typeof o === 'object') {
    out = {};
    for (k in o) {
      if (Object.prototype.hasOwnProperty.call(o, k)) {
        s = k.replace(/([A-Z])/g, '_$1').toLowerCase();
        out[s] = toSnake(o[k]);
      }
    }
    return out;
  }
  return o;
}

function toUpper(o) {
  var out, k, i;
  if (isArr(o)) {
    out = [];
    for (i = 0; i < o.length; i++) out.push(toUpper(o[i]));
    return out;
  }
  if (o && typeof o === 'object') {
    out = {};
    for (k in o) {
      if (Object.prototype.hasOwnProperty.call(o, k)) out[k.toUpperCase()] = toUpper(o[k]);
    }
    return out;
  }
  return o;
}

/* ---------- unit tests ---------- */

function testDates() {
  var d;
  d = C.parseDt('09/30/2026 13:54');
  check('parseDt full', d instanceof Date && d.getFullYear() === 2026 && d.getMonth() === 8 && d.getDate() === 30 && d.getHours() === 13 && d.getMinutes() === 54, show(d));
  d = C.parseDt('03/15/1961');
  check('parseDt date only is midnight', d instanceof Date && d.getHours() === 0 && d.getMinutes() === 0 && d.getFullYear() === 1961, show(d));
  eq('parseDt padding', C.fmtDt(C.parseDt('9/3/2026 8:05')), '09/03/2026 08:05');
  eq('parseDt impossible day', C.parseDt('02/30/2026 10:00'), null);
  eq('parseDt impossible month', C.parseDt('13/01/2026 10:00'), null);
  eq('parseDt impossible hour', C.parseDt('01/01/2026 24:00'), null);
  eq('parseDt impossible minute', C.parseDt('01/01/2026 10:60'), null);
  eq('parseDt non leap Feb 29', C.parseDt('02/29/2027 10:00'), null);
  check('parseDt leap Feb 29', C.parseDt('02/29/2028 10:00') instanceof Date, '');
  eq('parseDt garbage', C.parseDt('not a date'), null);
  eq('parseDt empty', C.parseDt(''), null);
  eq('parseDt null', C.parseDt(null), null);
  eq('parseDt undefined', C.parseDt(undefined), null);
  eq('parseDt number', C.parseDt(12345), null);
  eq('parseDt object', C.parseDt({}), null);
  eq('fmtDt roundtrip', C.fmtDt(C.parseDt('10/01/2026 11:01')), '10/01/2026 11:01');
  eq('fmtDt midnight', C.fmtDt(new Date(2026, 0, 2, 0, 0)), '01/02/2026 00:00');
  eq('fmtDt null', C.fmtDt(null), '');
  eq('fmtDt invalid date', C.fmtDt(new Date('x')), '');
  eq('fmtDt string', C.fmtDt('abc'), '');
}

function testAge() {
  var now = new Date(2026, 9, 1, 12, 0);
  eq('age after birthday', C.ageYears('03/15/1961', now), 65);
  eq('age before birthday', C.ageYears('11/15/1961', now), 64);
  eq('age on birthday', C.ageYears('10/01/1961', now), 65);
  eq('age day before birthday', C.ageYears('10/02/1961', now), 64);
  eq('age infant', C.ageYears('06/01/2026', now), 0);
  eq('age future birth', C.ageYears('01/01/2030', now), null);
  eq('age blank', C.ageYears('', now), null);
  eq('age null', C.ageYears(null, now), null);
  eq('age bad', C.ageYears('xx', now), null);
  eq('age Date arg', C.ageYears(new Date(1961, 2, 15), now), 65);
  check('age default now', typeof C.ageYears('03/15/1961') === 'number', '');
}

function testAsList() {
  var a, r;
  a = [{ x: 1 }, { x: 2 }];
  r = C.asList(a);
  check('asList array', isArr(r) && r.length === 2 && r[0].x === 1 && r[1].x === 2, show(r));
  r = C.asList({ x: 1, y: 'a' });
  check('asList single object', isArr(r) && r.length === 1 && r[0].x === 1, show(r));
  r = C.asList({ '0': { x: 1 }, '1': { x: 2 }, '2': { x: 3 } });
  check('asList index keyed', isArr(r) && r.length === 3 && r[0].x === 1 && r[2].x === 3, show(r));
  r = C.asList({ '2': { x: 2 }, '1': { x: 1 }, '10': { x: 10 } });
  check('asList index keyed numeric order', isArr(r) && r.length === 3 && r[0].x === 1 && r[1].x === 2 && r[2].x === 10, show(r));
  r = C.asList({ resultVal: ['1', '2', '3'], units: ['a', 'b', 'c'] });
  check('asList parallel arrays', isArr(r) && r.length === 3 && r[1].resultVal === '2' && r[2].units === 'c', show(r));
  r = C.asList({ resultVal: ['1', '2'], units: 'mg' });
  check('asList parallel arrays with scalar', isArr(r) && r.length === 2 && r[1].units === 'mg', show(r));
  check('asList empty array', isArr(C.asList([])) && C.asList([]).length === 0, '');
  check('asList empty object', isArr(C.asList({})) && C.asList({}).length === 0, '');
  check('asList null', isArr(C.asList(null)) && C.asList(null).length === 0, '');
  check('asList undefined', isArr(C.asList(undefined)) && C.asList(undefined).length === 0, '');
  check('asList empty string', isArr(C.asList('')) && C.asList('').length === 0, '');
  check('asList number', isArr(C.asList(5)) && C.asList(5).length === 0, '');
  check('asList string', isArr(C.asList('abc')) && C.asList('abc').length === 0, '');
  r = C.asList(a);
  r.push({ x: 3 });
  eq('asList returns a copy', a.length, 2);
}

function testGetKey() {
  eq('getKey exact', C.getKey({ resultVal: 5 }, 'resultVal'), 5);
  eq('getKey snake_case', C.getKey({ result_val: 5 }, 'resultVal'), 5);
  eq('getKey UPPER', C.getKey({ RESULT_VAL: 5 }, 'resultVal'), 5);
  eq('getKey UPPER no underscore', C.getKey({ RESULTVAL: 5 }, 'result_val'), 5);
  eq('getKey mixed query', C.getKey({ resultval: 7 }, 'RESULT_VAL'), 7);
  eq('getKey missing', C.getKey({ a: 1 }, 'b'), undefined);
  eq('getKey null obj', C.getKey(null, 'b'), undefined);
  eq('getKey undefined obj', C.getKey(undefined, 'b'), undefined);
  eq('getKey string obj', C.getKey('abc', 'length'), undefined);
  eq('getKey array obj', C.getKey([1], '0'), undefined);
  eq('getKey inherited ignored', C.getKey({}, 'toString'), undefined);
}

function testFreq() {
  var seen = {
    'BID': 12,
    'Daily': 24,
    'ONCE Unsched': null,
    'Once': null,
    'every 12 hr INT': 12,
    'every 18 hr INT': 18,
    'every 24 hr INT': 24,
    'every 36 hr INT': 36,
    'every 48 hr INT': 48,
    'every 6 hr INT': 6,
    'every 6 hrs': 6,
    'every 8 hr INT': 8
  };
  var k;
  for (k in seen) {
    if (Object.prototype.hasOwnProperty.call(seen, k)) eq('freq "' + k + '"', C.freqToHours(k), seen[k]);
  }
  eq('freq lower bid', C.freqToHours('bid'), 12);
  eq('freq TID', C.freqToHours('TID'), 8);
  eq('freq QID', C.freqToHours('QID'), 6);
  eq('freq QDay', C.freqToHours('QDay'), 24);
  eq('freq q24h', C.freqToHours('q24h'), 24);
  eq('freq Q12H', C.freqToHours('Q12H'), 12);
  eq('freq q 8 hours', C.freqToHours('q 8 hours'), 8);
  eq('freq every 8 hour', C.freqToHours('EVERY 8 HOUR'), 8);
  eq('freq every 1.5 hr', C.freqToHours('every 1.5 hr'), 1.5);
  eq('freq QOD', C.freqToHours('QOD'), 48);
  eq('freq every other day', C.freqToHours('Every other day'), 48);
  eq('freq PRN', C.freqToHours('PRN'), null);
  eq('freq q6h PRN', C.freqToHours('q6h PRN'), null);
  eq('freq blank', C.freqToHours(''), null);
  eq('freq spaces', C.freqToHours('   '), null);
  eq('freq null', C.freqToHours(null), null);
  eq('freq undefined', C.freqToHours(undefined), null);
  eq('freq unknown', C.freqToHours('with meals'), null);
  eq('freq number', C.freqToHours(12), null);
  eq('freq every 0 hr', C.freqToHours('every 0 hr'), null);
  eq('freq STAT', C.freqToHours('STAT'), null);
}

function testUnits() {
  eq('doseToMg mg', C.doseToMg(1000, 'mg'), 1000);
  eq('doseToMg g', C.doseToMg(1.25, 'g'), 1250);
  eq('doseToMg g string', C.doseToMg('1.5', 'g'), 1500);
  eq('doseToMg MG upper', C.doseToMg('750', ' MG '), 750);
  eq('doseToMg unknown unit', C.doseToMg(5, 'units'), null);
  eq('doseToMg blank unit', C.doseToMg(5, ''), null);
  eq('doseToMg null value', C.doseToMg(null, 'mg'), null);
  eq('doseToMg text value', C.doseToMg('abc', 'mg'), null);
  eq('doseToMg undefined', C.doseToMg(undefined, undefined), null);
  eq('infuse hr', C.infuseToHours(2, 'hr'), 2);
  eq('infuse hour', C.infuseToHours('1.5', 'hour'), 1.5);
  eq('infuse hrs', C.infuseToHours(3, 'hrs'), 3);
  near('infuse min 90', C.infuseToHours(90, 'min'), 1.5, 1e-12);
  near('infuse minute 60', C.infuseToHours(60, 'minutes'), 1, 1e-12);
  eq('infuse unknown unit', C.infuseToHours(2, 'days'), null);
  eq('infuse blank', C.infuseToHours('', 'hr'), null);
  eq('infuse null', C.infuseToHours(null, null), null);
  eq('IV route IV', C.isIvRoute('IV'), true);
  eq('IV route IV Piggyback', C.isIvRoute('IV Piggyback'), true);
  eq('IV route IV Push', C.isIvRoute('IV Push'), true);
  eq('IV route IVPB', C.isIvRoute('IVPB'), true);
  eq('IV route lower', C.isIvRoute(' iv piggyback'), true);
  eq('IV route Oral', C.isIvRoute('Oral'), false);
  eq('IV route Topical', C.isIvRoute('Topical'), false);
  eq('IV route IRR', C.isIvRoute('IRR'), false);
  eq('IV route N/A', C.isIvRoute('N/A'), false);
  eq('IV route blank', C.isIvRoute(''), false);
  eq('IV route null', C.isIvRoute(null), false);
  eq('IV route undefined', C.isIvRoute(undefined), false);
  eq('weight kg', C.weightKg('72.575', 'kg'), 72.575);
  near('weight lb', C.weightKg('160', 'lb'), 72.5748, 1e-4);
  near('weight lbs', C.weightKg(100, 'lbs'), 45.359237, 1e-9);
  near('weight oz', C.weightKg(16, 'oz'), 0.453592368, 1e-9);
  near('weight g', C.weightKg(3500, 'g'), 3.5, 1e-12);
  eq('weight blank units assumed kg', C.weightKg('70', ''), 70);
  eq('weight unknown units', C.weightKg('70', 'stone'), null);
  eq('weight text', C.weightKg('abc', 'kg'), null);
  eq('weight zero', C.weightKg('0', 'kg'), null);
  eq('weight null', C.weightKg(null, null), null);
  eq('height cm', C.heightCm('175', 'cm'), 175);
  near('height in', C.heightCm('69', 'in'), 175.26, 1e-9);
  near('height inches', C.heightCm(70, 'inches'), 177.8, 1e-9);
  near('height m', C.heightCm('1.75', 'm'), 175, 1e-9);
  near('height ft', C.heightCm(6, 'ft'), 182.88, 1e-9);
  eq('height blank units assumed cm', C.heightCm('170', ''), 170);
  eq('height unknown units', C.heightCm('170', 'cubit'), null);
  eq('height text', C.heightCm('tall', 'cm'), null);
  eq('height null', C.heightCm(null, null), null);
  eq('parseNum plain', C.parseNum('21'), 21);
  eq('parseNum decimal', C.parseNum('0.4'), 0.4);
  eq('parseNum negative', C.parseNum('-1.5'), -1.5);
  eq('parseNum padded', C.parseNum(' 14 '), 14);
  eq('parseNum number', C.parseNum(7.5), 7.5);
  eq('parseNum less-than', C.parseNum('<2.0'), null);
  eq('parseNum text', C.parseNum('see comment'), null);
  eq('parseNum unit suffix', C.parseNum('14 mcg/mL'), null);
  eq('parseNum blank', C.parseNum(''), null);
  eq('parseNum null', C.parseNum(null), null);
  eq('parseNum NaN', C.parseNum(NaN), null);
  eq('parseNum object', C.parseNum({}), null);
}

/* ---------- model tests ---------- */

function checkSiteModel(label, m, p, reg) {
  var now = new Date();
  eq(label + ' patientName', m.patientName, 'TEST, VANCOMYCIN');
  eq(label + ' fin', m.fin, '000000');
  eq(label + ' sex', m.sex, '1');
  eqDt(label + ' birthDate', m.birthDate, '03/15/1961 00:00');
  eq(label + ' ageYears', m.ageYears, C.ageYears('03/15/1961', now));
  check(label + ' height', m.height !== null && m.height.cm === 175 && m.height.units === 'cm' && m.height.raw === '175', show(m.height));
  check(label + ' weight', m.weight !== null && m.weight.kg === 72.575 && m.weight.units === 'kg', show(m.weight));
  eqDt(label + ' weight dt', m.weight && m.weight.dt, '09/28/2026 13:25');
  eq(label + ' scr count', m.scr.length, 5);
  eq(label + ' scr[0] value', m.scr[0].value, 0.4);
  eq(label + ' scr[0] units', m.scr[0].units, 'mg/dL');
  eqDt(label + ' scr[0] dt', m.scr[0].dt, '10/01/2026 11:01');
  eq(label + ' scr[0] dtStr', m.scr[0].dtStr, '10/01/2026 11:01');
  eqDt(label + ' scr[4] dt', m.scr[4].dt, '09/28/2026 08:08');
  eq(label + ' latestScr', m.latestScr && m.latestScr.value, 0.4);
  eq(label + ' levels count', m.levels.length, 2);
  eq(label + ' levels[0] is most recent peak', m.levels[0].type + ':' + m.levels[0].value, 'PEAK:21');
  eq(label + ' levels[1] is trough', m.levels[1].type + ':' + m.levels[1].value, 'TROUGH:14');
  eq(label + ' level label', m.levels[0].label, 'Vancomycin Peak');
  eq(label + ' admins count', m.admins.length, 8);
  eqDt(label + ' admins[0] start', m.admins[0].start, '10/01/2026 10:35');
  eqDt(label + ' admins[0] end', m.admins[0].end, '10/01/2026 12:35');
  eq(label + ' admins[0] doseMg', m.admins[0].doseMg, 1000);
  eq(label + ' admins[0] isIv', m.admins[0].isIv, true);
  eq(label + ' admins[7] doseMg', m.admins[7].doseMg, 1500);
  eq(label + ' admins[7] orderId', m.admins[7].orderId, 1000);
  eq(label + ' orders count', m.orders.length, 1);
  check(label + ' currentOrder', m.currentOrder !== null && m.currentOrder === m.orders[0], '');
  eq(label + ' order tauHr', m.currentOrder.tauHr, 12);
  eq(label + ' order tinfHr', m.currentOrder.tinfHr, 2);
  eq(label + ' order doseMg', m.currentOrder.doseMg, 1000);
  eq(label + ' order mnemonic', m.currentOrder.mnemonic, 'vancomycin/NaCl 0.9% Premix Galaxy bag');
  check(label + ' order displayLine', m.currentOrder.displayLine.indexOf('every 12 hr INT') !== -1, m.currentOrder.displayLine);
  eq(label + ' peak value', p.peak && p.peak.value, 21);
  eqDt(label + ' peak dt', p.peak && p.peak.dt, '09/30/2026 13:54');
  eq(label + ' trough value', p.trough && p.trough.value, 14);
  eqDt(label + ' trough dt', p.trough && p.trough.dt, '09/30/2026 10:21');
  eqDt(label + ' doseBeforePeak', p.doseBeforePeak && p.doseBeforePeak.start, '09/30/2026 10:29');
  eq(label + ' doseBeforePeak startStr', p.doseBeforePeak && p.doseBeforePeak.startStr, '09/30/2026 10:29');
  eqDt(label + ' doseBeforeTrough', p.doseBeforeTrough && p.doseBeforeTrough.start, '09/29/2026 22:44');
  eq(label + ' no pairing notes', p.notes.length, 0);
  check(label + ' regimen', reg !== null && reg.doseMg === 1000 && reg.tauHr === 12 && reg.tinfHr === 2 && reg.tdd === 2000, show(reg));
}

function testSiteFixture() {
  var ctx = siteContext(), m, p, reg;
  m = C.normalize(ctx);
  p = C.autoPair(m);
  reg = C.regimen(m);
  checkSiteModel('site camel', m, p, reg);

  m = C.normalize(toSnake(siteContext()));
  checkSiteModel('site snake', m, C.autoPair(m), C.regimen(m));

  m = C.normalize(toUpper(siteContext()));
  checkSiteModel('site UPPER', m, C.autoPair(m), C.regimen(m));

  m = C.normalize({ VC_CTX: siteContext() });
  checkSiteModel('site VC_CTX root', m, C.autoPair(m), C.regimen(m));

  m = C.normalize({ vc_ctx: toSnake(siteContext()) });
  checkSiteModel('site vc_ctx snake root', m, C.autoPair(m), C.regimen(m));

  ctx = siteContext();
  ctx.orders = ctx.orders[0];
  m = C.normalize(ctx);
  checkSiteModel('site orders single object', m, C.autoPair(m), C.regimen(m));

  ctx = siteContext();
  ctx.levels = { '1': ctx.levels[0], '2': ctx.levels[1] };
  ctx.admins = { '0': ctx.admins[0], '1': ctx.admins[1], '2': ctx.admins[2], '3': ctx.admins[3], '4': ctx.admins[4], '5': ctx.admins[5], '6': ctx.admins[6], '7': ctx.admins[7] };
  m = C.normalize(ctx);
  checkSiteModel('site index keyed lists', m, C.autoPair(m), C.regimen(m));

  ctx = siteContext();
  ctx.levelCnt = 99;
  ctx.adminCnt = 0;
  ctx.scrCnt = 1;
  m = C.normalize(ctx);
  checkSiteModel('site counts disagree', m, C.autoPair(m), C.regimen(m));

  ctx = siteContext();
  ctx.scr = { resultVal: ['0.4', '0.5'], units: ['mg/dL', 'mg/dL'], dt: ['10/01/2026 11:01', '09/30/2026 06:50'] };
  m = C.normalize(ctx);
  check('site parallel-array scr', m.scr.length === 2 && m.scr[0].value === 0.4 && m.scr[1].value === 0.5, show(m.scr));

  ctx = siteContext();
  ctx.levels = [ctx.levels[1], ctx.levels[0]];
  ctx.admins = [ctx.admins[7], ctx.admins[3], ctx.admins[0], ctx.admins[2]];
  ctx.scr = [ctx.scr[4], ctx.scr[0], ctx.scr[2]];
  m = C.normalize(ctx);
  eq('sorted levels recent first', m.levels[0].type, 'PEAK');
  eqDt('sorted admins recent first', m.admins[0].start, '10/01/2026 10:35');
  eqDt('sorted admins oldest last', m.admins[3].start, '09/27/2026 22:36');
  eq('sorted scr recent first', m.scr[0].value, 0.4);
  eq('latestScr after sort', m.latestScr.value, 0.4);

  ctx = siteContext();
  ctx.scr = [
    { resultVal: '0.5', units: 'mg/dL', dt: '09/29/2026 05:59' },
    { resultVal: '0.5', units: 'mg/dL', dt: '09/28/2026 19:25' },
    { resultVal: '0.5', units: 'mg/dL', dt: '09/28/2026 08:08' },
    { resultVal: '0.9', units: 'mg/dL', dt: '09/27/2026 08:08' },
    { resultVal: '1.0', units: 'mg/dL', dt: '09/26/2026 08:08' },
    { resultVal: '1.1', units: 'mg/dL', dt: '09/25/2026 08:08' },
    { resultVal: '1.2', units: 'mg/dL', dt: '09/24/2026 08:08' }
  ];
  m = C.normalize(ctx);
  eq('scr capped at 5', m.scr.length, 5);

  ctx = siteContext();
  ctx.scr = [{ resultVal: '<0.2', units: 'mg/dL', dt: '10/01/2026 11:01' }, { resultVal: '0.6', units: 'mg/dL', dt: '09/30/2026 06:50' }];
  m = C.normalize(ctx);
  check('scr non-numeric kept, value null', m.scr.length === 2 && m.scr[0].value === null && m.scr[0].raw === '<0.2', show(m.scr));
  eq('latestScr skips non-numeric', m.latestScr && m.latestScr.value, 0.6);
}

function testWeightHeightUnits() {
  var ctx = siteContext(), m;
  ctx.weightVal = '160';
  ctx.weightUnits = 'lb';
  ctx.heightVal = '69';
  ctx.heightUnits = 'in';
  m = C.normalize(ctx);
  near('normalize lb to kg', m.weight && m.weight.kg, 72.5748, 1e-4);
  eq('normalize keeps raw weight', m.weight && m.weight.raw, '160');
  eq('normalize keeps weight units', m.weight && m.weight.units, 'lb');
  near('normalize in to cm', m.height && m.height.cm, 175.26, 1e-9);
  ctx.weightVal = 'abc';
  ctx.heightVal = '';
  m = C.normalize(ctx);
  eq('bad weight -> null', m.weight, null);
  eq('blank height -> null', m.height, null);
  ctx = siteContext();
  ctx.sex = 'FEMALE';
  eq('sex FEMALE', C.normalize(ctx).sex, '0');
  ctx.sex = 'female';
  eq('sex female lower', C.normalize(ctx).sex, '0');
  ctx.sex = 'M';
  eq('sex M', C.normalize(ctx).sex, '1');
  ctx.sex = 'UNKNOWN';
  eq('sex UNKNOWN', C.normalize(ctx).sex, '');
  ctx.sex = '';
  eq('sex blank', C.normalize(ctx).sex, '');
}

function testGrams() {
  var ctx = siteContext(), m;
  ctx.orders = [{
    orderId: 7, mnemonic: 'vancomycin 1.25 g', displayLine: 'x', origDt: '10/01/2026 08:00',
    strengthDose: 1.25, strengthUnit: 'g', freq: 'every 24 hr INT', infuseOver: 90, infuseUnit: 'min', route: 'IV'
  }];
  m = C.normalize(ctx);
  check('order in grams', m.currentOrder && m.currentOrder.doseMg === 1250 && m.currentOrder.tauHr === 24 && m.currentOrder.tinfHr === 1.5, show(m.currentOrder));
  eq('regimen tdd grams', C.regimen(m).tdd, 1250);
  ctx.admins = [{ orderId: 7, startDt: '10/01/2026 08:30', endDt: '', dose: 1.25, doseUnit: 'g', route: 'IV' }];
  m = C.normalize(ctx);
  eq('admin in grams', m.admins[0].doseMg, 1250);
  eq('admin blank end', m.admins[0].end, null);
  ctx.admins = [
    { orderId: 9, startDt: '10/01/2026 15:05', endDt: '10/01/2026 17:05', dose: 750, doseUnit: 'mg', route: 'IV Piggyback' },
    { orderId: 9, startDt: '10/01/2026 15:05', endDt: '10/01/2026 17:05', dose: 250, doseUnit: 'mL', route: 'IV Piggyback' }
  ];
  m = C.normalize(ctx);
  eq('sodium chloride bag excluded', m.admins.length, 1);
  eq('vancomycin dose kept', m.admins[0].doseMg, 750);
}

function testRegimenRounding() {
  var m, ctx = siteContext();
  ctx.orders = [{
    orderId: 8, mnemonic: 'vancomycin', displayLine: '', origDt: '10/01/2026 08:00',
    strengthDose: 1000, strengthUnit: 'mg', freq: 'every 18 hr INT', infuseOver: 2, infuseUnit: 'hr', route: 'IV Piggyback'
  }];
  m = C.normalize(ctx);
  eq('regimen tdd rounded to 1 decimal', C.regimen(m).tdd, 1333.3);
  eq('regimen tau 18', C.regimen(m).tauHr, 18);
  eq('regimen null model', C.regimen(null), null);
  eq('regimen no current order', C.regimen({ currentOrder: null }), null);
  eq('regimen garbage', C.regimen('x'), null);
  ctx.orders[0].infuseOver = '';
  m = C.normalize(ctx);
  eq('regimen tinf null when missing', C.regimen(m).tinfHr, null);
}

function testOralIgnored() {
  var ctx = siteContext(), m, p;
  ctx.admins.unshift({ orderId: 55, startDt: '09/30/2026 12:00', endDt: '09/30/2026 12:05', dose: 125, doseUnit: 'mg', route: 'Oral' });
  ctx.admins.unshift({ orderId: 56, startDt: '09/30/2026 10:25', endDt: '', dose: 125, doseUnit: 'mg', route: 'Topical' });
  m = C.normalize(ctx);
  check('oral admins kept in model but not IV', m.admins.length === 10 && m.admins[2].isIv === false && m.admins[2].route === 'Oral' && m.admins[4].isIv === false && m.admins[4].route === 'Topical', show(m.admins));
  p = C.autoPair(m);
  eqDt('oral admin ignored for peak dose', p.doseBeforePeak && p.doseBeforePeak.start, '09/30/2026 10:29');
  eqDt('oral/topical ignored for trough dose', p.doseBeforeTrough && p.doseBeforeTrough.start, '09/29/2026 22:44');
  eq('lastAdminBefore ignores oral', C.fmtDt(C.lastAdminBefore(m.admins, C.parseDt('09/30/2026 13:00')).start), '09/30/2026 10:29');

  ctx = siteContext();
  ctx.admins = [{ orderId: 55, startDt: '09/30/2026 10:00', endDt: '', dose: 125, doseUnit: 'mg', route: 'Oral' }];
  m = C.normalize(ctx);
  p = C.autoPair(m);
  eq('only oral admin -> no dose before peak', p.doseBeforePeak, null);
  check('note when no admin before peak', hasNote(p.notes, 'before the peak'), show(p.notes));
  check('note when no admin before trough', hasNote(p.notes, 'before the trough'), show(p.notes));
}

function testCurrentOrder() {
  var ctx = siteContext(), m, once, oral, newer;
  once = { orderId: 2000, mnemonic: 'vancomycin once', displayLine: 'once', origDt: '10/01/2026 09:00', strengthDose: 1500, strengthUnit: 'mg', freq: 'Once', infuseOver: 2, infuseUnit: 'hr', route: 'IV Piggyback' };
  oral = { orderId: 2001, mnemonic: 'vancomycin oral', displayLine: 'oral', origDt: '10/01/2026 09:30', strengthDose: 125, strengthUnit: 'mg', freq: 'every 6 hr INT', infuseOver: '', infuseUnit: '', route: 'Oral' };
  newer = { orderId: 2002, mnemonic: 'vancomycin newer', displayLine: 'newer', origDt: '10/01/2026 08:00', strengthDose: 1250, strengthUnit: 'mg', freq: 'every 24 hr INT', infuseOver: 2, infuseUnit: 'hr', route: 'IV Piggyback' };
  ctx.orders = [once, ctx.orders[0], oral];
  m = C.normalize(ctx);
  eq('once-only order not chosen', m.currentOrder && m.currentOrder.orderId, 1001);
  eq('oral order not chosen', m.currentOrder && m.currentOrder.route, 'IV Piggyback');
  eq('orders all kept', m.orders.length, 3);
  eq('once order tauHr null', m.orders[0].tauHr, null);
  eq('oral order isIv false', m.orders[2].isIv, false);

  ctx.orders = [ctx.orders[1], newer];
  m = C.normalize(ctx);
  eq('most recent origDt wins', m.currentOrder && m.currentOrder.orderId, 2002);

  ctx.orders = [newer, siteContext().orders[0]];
  m = C.normalize(ctx);
  eq('most recent origDt wins regardless of order', m.currentOrder && m.currentOrder.orderId, 2002);

  newer.origDt = '09/28/2026 10:00';
  ctx.orders = [siteContext().orders[0], newer];
  m = C.normalize(ctx);
  eq('orderId breaks origDt tie', m.currentOrder && m.currentOrder.orderId, 2002);

  ctx.orders = [once, oral];
  m = C.normalize(ctx);
  eq('no schedulable IV order -> null currentOrder', m.currentOrder, null);
  eq('regimen null with no current order', C.regimen(m), null);
}

function testPairing() {
  var ctx, m, p;

  // no peak
  ctx = siteContext();
  ctx.levels = [ctx.levels[1]];
  m = C.normalize(ctx);
  p = C.autoPair(m);
  eq('no peak: peak null', p.peak, null);
  eq('no peak: trough still returned', p.trough && p.trough.value, 14);
  eqDt('no peak: dose before trough', p.doseBeforeTrough && p.doseBeforeTrough.start, '09/29/2026 22:44');
  check('no peak: no missing-level note', !hasNote(p.notes, 'No numeric'), show(p.notes));

  // no levels at all
  ctx = siteContext();
  ctx.levels = [];
  p = C.autoPair(C.normalize(ctx));
  check('no levels: nothing paired', p.peak === null && p.trough === null && p.doseBeforePeak === null && p.doseBeforeTrough === null, show(p));
  check('no levels: no missing-level notes', !hasNote(p.notes, 'No numeric'), show(p.notes));

  // trough beyond 36 h
  ctx = siteContext();
  ctx.levels[1].dt = '09/28/2026 10:21';
  m = C.normalize(ctx);
  p = C.autoPair(m);
  eq('far trough: peak kept', p.peak && p.peak.value, 21);
  eq('far trough: trough null', p.trough, null);
  eq('far trough: doseBeforeTrough null', p.doseBeforeTrough, null);
  check('far trough: no 36-hour note', !hasNote(p.notes, '36 hours'), show(p.notes));

  // trough just inside 36 h after the peak
  ctx = siteContext();
  ctx.levels[1].dt = '10/02/2026 01:50';
  p = C.autoPair(C.normalize(ctx));
  check('trough 35.9 h after peak accepted', p.trough !== null, show(p.notes));

  // non-numeric peak ignored, older numeric peak used
  ctx = siteContext();
  ctx.levels.unshift({ levelType: 'PEAK', eventDisp: 'Vancomycin Peak', resultVal: '<2.0', units: 'mcg/mL', dt: '10/01/2026 09:00' });
  p = C.autoPair(C.normalize(ctx));
  eq('non-numeric peak skipped', p.peak && p.peak.value, 21);

  // closest trough wins (either side of the peak)
  ctx = siteContext();
  ctx.levels.push({ levelType: 'TROUGH', eventDisp: 'Vancomycin Trough', resultVal: '12', units: 'mcg/mL', dt: '10/01/2026 10:30' });
  ctx.levels.push({ levelType: 'TROUGH', eventDisp: 'Vancomycin Trough', resultVal: '11', units: 'mcg/mL', dt: '09/30/2026 14:30' });
  p = C.autoPair(C.normalize(ctx));
  eq('closest trough chosen (after the peak)', p.trough && p.trough.value, 11);
  eqDt('closest trough dt', p.trough && p.trough.dt, '09/30/2026 14:30');

  // random levels are never paired
  ctx = siteContext();
  ctx.levels = [{ levelType: 'RANDOM', eventDisp: 'Vancomycin Random', resultVal: '9', units: 'mcg/mL', dt: '09/30/2026 20:00' }];
  p = C.autoPair(C.normalize(ctx));
  check('random level not used', p.peak === null && p.trough === null, show(p));

  // peak drawn before infusion end
  ctx = siteContext();
  ctx.levels[0].dt = '09/30/2026 11:30';
  m = C.normalize(ctx);
  p = C.autoPair(m);
  check('peak before infusion end note', hasNote(p.notes, 'before the infusion'), show(p.notes));
  eqDt('peak before infusion end still pairs dose', p.doseBeforePeak && p.doseBeforePeak.start, '09/30/2026 10:29');

  // levels more than one dosing interval apart
  ctx = siteContext();
  ctx.levels[1].dt = '09/29/2026 22:30';
  p = C.autoPair(C.normalize(ctx));
  check('levels more than one interval apart stay paired', p.peak !== null && p.trough !== null, show(p));
  check('no dosing-interval note', !hasNote(p.notes, 'one dosing interval'), show(p.notes));

  // level with no time
  ctx = siteContext();
  ctx.levels[0].dt = '';
  p = C.autoPair(C.normalize(ctx));
  eq('peak without time: peak kept', p.peak && p.peak.value, 21);
  eq('peak without time: no dose', p.doseBeforePeak, null);
  eq('peak without time: no trough pairing', p.trough, null);
  check('peak without time: note', p.notes.length >= 1, show(p.notes));
}

function testLastAdminBefore() {
  var m = C.normalize(siteContext()), a;
  a = C.lastAdminBefore(m.admins, C.parseDt('09/30/2026 10:29'));
  eqDt('strictly before (equal time excluded)', a && a.start, '09/29/2026 22:44');
  a = C.lastAdminBefore(m.admins, C.parseDt('09/30/2026 10:30'));
  eqDt('one minute after dose start', a && a.start, '09/30/2026 10:29');
  eq('before the first admin', C.lastAdminBefore(m.admins, C.parseDt('09/01/2026 00:00')), null);
  a = C.lastAdminBefore(m.admins, C.parseDt('10/05/2026 00:00'));
  eqDt('after everything -> latest', a && a.start, '10/01/2026 10:35');
  a = C.lastAdminBefore(m.admins, '09/30/2026 13:54');
  eqDt('string date accepted', a && a.start, '09/30/2026 10:29');
  eq('null date', C.lastAdminBefore(m.admins, null), null);
  eq('null admins', C.lastAdminBefore(null, new Date()), null);
  eq('empty admins', C.lastAdminBefore([], new Date()), null);
  eq('garbage admins', C.lastAdminBefore([null, 5, {}, { isIv: true }], new Date()), null);
  eq('garbage date', C.lastAdminBefore(m.admins, 'zzz'), null);
}

function testEmptyAndBad() {
  var inputs = [{}, null, undefined, 'abc', 42, [], { VC_CTX: {} }, { vcCtx: null }, { levels: 'x', admins: 5, orders: null, scr: [null, 1, 'a'] }], i, m, p, reg, label;
  for (i = 0; i < inputs.length; i++) {
    label = 'bad input #' + i;
    m = C.normalize(inputs[i]);
    check(label + ' normalize returns model', m && typeof m === 'object' && isArr(m.scr) && isArr(m.levels) && isArr(m.admins) && isArr(m.orders), show(m));
    p = C.autoPair(m);
    reg = C.regimen(m);
    check(label + ' autoPair empty', p.peak === null && p.trough === null && p.doseBeforePeak === null && p.doseBeforeTrough === null && isArr(p.notes), show(p));
    eq(label + ' regimen null', reg, null);
  }
  m = C.normalize({});
  eq('empty ctx patientName', m.patientName, '');
  eq('empty ctx fin', m.fin, '');
  eq('empty ctx statusMsg', m.statusMsg, '');
  eq('empty ctx birthDate', m.birthDate, null);
  eq('empty ctx ageYears', m.ageYears, null);
  eq('empty ctx sex', m.sex, '');
  eq('empty ctx height', m.height, null);
  eq('empty ctx weight', m.weight, null);
  eq('empty ctx scr', m.scr.length, 0);
  eq('empty ctx levels', m.levels.length, 0);
  eq('empty ctx admins', m.admins.length, 0);
  eq('empty ctx orders', m.orders.length, 0);
  eq('empty ctx currentOrder', m.currentOrder, null);
  eq('empty ctx latestScr', m.latestScr, null);
  check('empty ctx autoPair has no missing-level note', !hasNote(C.autoPair(m).notes, 'No numeric'), show(C.autoPair(m).notes));
  check('autoPair(null) safe', C.autoPair(null).notes.length === 0, '');
  check('autoPair(garbage) safe', C.autoPair({ levels: 5, admins: 'x' }).peak === null, '');

  m = C.normalize({ patientName: 'X', scr: [{ resultVal: '', units: '', dt: '' }], levels: [{ levelType: '', eventDisp: '', resultVal: '', dt: '' }], admins: [{}], orders: [{}] });
  check('blank list items dropped', m.scr.length === 0 && m.levels.length === 0 && m.admins.length === 0 && m.orders.length === 0, show(m));
  eq('partial ctx patientName', m.patientName, 'X');
}

function testLevelTypeInference() {
  var m = C.normalize({
    levels: [
      { levelType: '', eventDisp: 'Vancomycin Peak', resultVal: '30', dt: '09/30/2026 13:54' },
      { levelType: 'trough', eventDisp: '', resultVal: '12', dt: '09/30/2026 10:21' },
      { levelType: '', eventDisp: 'Vancomycin Level', resultVal: '15', dt: '09/30/2026 08:00' }
    ]
  });
  eq('type inferred from event_disp peak', m.levels[0].type, 'PEAK');
  eq('type lower-case trough', m.levels[1].type, 'TROUGH');
  eq('label defaults to type', m.levels[1].label, 'Trough');
  eq('unknown level is RANDOM', m.levels[2].type, 'RANDOM');
}

function main() {
  testDates();
  testAge();
  testAsList();
  testGetKey();
  testFreq();
  testUnits();
  testSiteFixture();
  testWeightHeightUnits();
  testGrams();
  testRegimenRounding();
  testOralIgnored();
  testCurrentOrder();
  testPairing();
  testLastAdminBefore();
  testEmptyAndBad();
  testLevelTypeInference();
  console.log('SUMMARY passed=' + passed + ' failed=' + failed);
  if (failed > 0) process.exit(1);
}

main();

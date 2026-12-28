var fs = require('fs');
var path = require('path');
var PK = require('../static_content/js/pha_vanc_pk.js');

var passed = 0;
var failed = 0;

function show(x) {
  if (x === null) return 'null';
  if (x === undefined) return 'undefined';
  if (typeof x === 'number') return String(x);
  if (x instanceof Date) return 'Date(' + x.getTime() + ')';
  return String(x);
}

function check(name, cond, detail) {
  if (cond) {
    passed = passed + 1;
    console.log('PASS ' + name);
  } else {
    failed = failed + 1;
    console.log('FAIL ' + name + (detail ? ' — ' + detail : ''));
  }
}

function relClose(actual, expected, tol) {
  var denom, err;
  if (expected === null || expected === 'N/A') return actual === null;
  if (typeof expected !== 'number' || typeof actual !== 'number') return false;
  if (!isFinite(actual) || !isFinite(expected)) return false;
  denom = Math.abs(expected);
  err = Math.abs(actual - expected);
  if (denom < 1e-12) return err <= tol;
  return err / denom <= tol;
}

function relDetail(actual, expected) {
  var rel;
  if (typeof actual === 'number' && typeof expected === 'number' && expected !== 0 && isFinite(expected)) {
    rel = Math.abs(actual - expected) / Math.abs(expected);
    return 'got ' + show(actual) + ' expected ' + show(expected) + ' rel ' + rel;
  }
  return 'got ' + show(actual) + ' expected ' + show(expected);
}

/* A predicted AUC24 outside 400-600 is shown as an error by design; nothing else may be. */
function onlyRangeErrors(errs) {
  return errs.length === 0 || (errs.length === 1 && errs[0].indexOf('Predicted AUC24 is outside') === 0);
}

function has(arr, needle) {
  var i;
  if (!arr) return false;
  for (i = 0; i < arr.length; i++) {
    if (String(arr[i]).indexOf(needle) !== -1) return true;
  }
  return false;
}

function badNumbers(obj, pathName, out) {
  var t, k, i, ms;
  if (obj === null || obj === undefined) return;
  t = typeof obj;
  if (t === 'number') {
    if (!isFinite(obj)) out.push(pathName);
    return;
  }
  if (t === 'string' || t === 'boolean') return;
  if (t === 'object') {
    if (Object.prototype.toString.call(obj) === '[object Array]') {
      for (i = 0; i < obj.length; i++) badNumbers(obj[i], pathName + '[' + i + ']', out);
      return;
    }
    if (typeof obj.getTime === 'function') {
      ms = obj.getTime();
      if (typeof ms !== 'number' || !isFinite(ms)) out.push(pathName);
      return;
    }
    for (k in obj) {
      if (Object.prototype.hasOwnProperty.call(obj, k)) badNumbers(obj[k], pathName + '.' + k, out);
    }
  }
}

function assertClean(name, values) {
  var bad = [];
  badNumbers(values, 'values', bad);
  check(name + ' no NaN/Infinity', bad.length === 0, bad.join(', '));
}

function copy(o) {
  var n = {};
  var k;
  for (k in o) {
    if (Object.prototype.hasOwnProperty.call(o, k)) n[k] = o[k];
  }
  return n;
}

function parseLocal(s) {
  var m;
  m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(s);
  if (!m) return null;
  return new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], 0, 0);
}

function revInput(src, asMs) {
  var o = {};
  var k;
  var dateKeys = {
    troughDt: 1,
    peakDt: 1,
    doseBetweenDt: 1,
    doseBeforeTroughDt: 1
  };
  for (k in src) {
    if (!Object.prototype.hasOwnProperty.call(src, k) || k === 'name') continue;
    if (dateKeys[k]) {
      o[k] = parseLocal(src[k]);
      if (asMs) o[k] = o[k].getTime();
    } else {
      o[k] = src[k];
    }
  }
  return o;
}

function isNA(v) {
  return v === null || v === 'N/A';
}

function pointAt(pts, tHr) {
  var i;
  for (i = 0; i < pts.length; i++) {
    if (Math.abs(pts[i][0] - tHr) <= 1e-8) return pts[i];
  }
  return null;
}

function maxPoint(pts) {
  var i, best;
  best = pts[0];
  for (i = 1; i < pts.length; i++) {
    if (pts[i][1] > best[1]) best = pts[i];
  }
  return best;
}

function loadGolden() {
  var raw = fs.readFileSync(path.join(__dirname, 'golden_cases.json'), 'utf8');
  if (raw.charCodeAt(0) === 0xFEFF) raw = raw.slice(1);
  return JSON.parse(raw);
}

function testInitialGolden(golden) {
  var i, c, r, exp, k, skip, obeseBand;
  skip = { ldLow: 1, ldHigh: 1, ldObeseLow: 1, ldObeseHigh: 1 };
  for (i = 0; i < golden.initial.length; i++) {
    c = golden.initial[i];
    r = PK.initial(c.input);
    check(c.name + ' ok', r.ok === true && onlyRangeErrors(r.errors), 'ok=' + r.ok + ' errors=' + r.errors.join(' | '));
    assertClean(c.name, r.values);
    exp = c.expected;
    for (k in exp) {
      if (!Object.prototype.hasOwnProperty.call(exp, k) || skip[k]) continue;
      if (isNA(exp[k])) {
        check(c.name + ' ' + k, r.values[k] === null, relDetail(r.values[k], null));
      } else {
        check(c.name + ' ' + k, relClose(r.values[k], exp[k], 1e-6), relDetail(r.values[k], exp[k]));
      }
    }
    obeseBand = !isNA(exp.ldObeseLow) || !isNA(exp.ldObeseHigh);
    check(c.name + ' ldObese', r.values.ldObese === obeseBand, 'got ' + show(r.values.ldObese));
    if (obeseBand) {
      check(c.name + ' ldLow obese band', relClose(r.values.ldLow, exp.ldObeseLow, 1e-6), relDetail(r.values.ldLow, exp.ldObeseLow));
      check(c.name + ' ldHigh obese band', relClose(r.values.ldHigh, exp.ldObeseHigh, 1e-6), relDetail(r.values.ldHigh, exp.ldObeseHigh));
    } else {
      check(c.name + ' ldLow', relClose(r.values.ldLow, exp.ldLow, 1e-6), relDetail(r.values.ldLow, exp.ldLow));
      check(c.name + ' ldHigh', relClose(r.values.ldHigh, exp.ldHigh, 1e-6), relDetail(r.values.ldHigh, exp.ldHigh));
    }
  }
}

function testRevisionGolden(golden) {
  var i, c, input, r, exp, k, endExpected;
  for (i = 0; i < golden.revision.length; i++) {
    c = golden.revision[i];
    input = revInput(c.input, false);
    r = PK.revision(input);
    check(c.name + ' ok', r.ok === true && r.errors.length === 0, 'ok=' + r.ok + ' errors=' + r.errors.join(' | '));
    assertClean(c.name, r.values);
    exp = c.expected;
    for (k in exp) {
      if (!Object.prototype.hasOwnProperty.call(exp, k) || k === 'endOfInfusionOA') continue;
      if (isNA(exp[k])) {
        check(c.name + ' ' + k, r.values[k] === null, relDetail(r.values[k], null));
      } else {
        check(c.name + ' ' + k, relClose(r.values[k], exp[k], 1e-6), relDetail(r.values[k], exp[k]));
      }
    }
    endExpected = input.doseBetweenDt.getTime() + input.tinf * 3600000;
    check(
      c.name + ' endOfInfusion',
      r.values.endOfInfusion instanceof Date && r.values.endOfInfusion.getTime() === endExpected,
      'got ' + show(r.values.endOfInfusion) + ' expected ' + endExpected
    );
  }
}

function testWarnings(golden) {
  var i, c, r;
  for (i = 0; i < golden.initial.length; i++) {
    c = golden.initial[i];
    r = PK.initial(c.input);
    check(c.name + ' no Crass warning', has(r.warnings, 'Crass') === false, r.warnings.join(' | '));
  }
  r = PK.initial(golden.initial[0].input);
  check('AUC outside 400-600 is an error', has(r.errors, 'Predicted AUC24'), r.errors.join(' | '));
  r = PK.initial(golden.initial[1].input);
  check('normal crclvd no AUC warning', has(r.warnings, 'Predicted AUC24') === false && has(r.warnings, 'Target AUC') === false, r.warnings.join(' | '));
}

function testErrors(golden) {
  var base, r, input, bad;

  base = copy(golden.initial[0].input);
  delete base.age;
  delete base.heightCm;
  r = PK.initial(base);
  check('missing inputs ok false', r.ok === false, 'ok=' + r.ok);
  check('missing inputs named', has(r.errors, 'Missing required inputs') && has(r.errors, 'Age') && has(r.errors, 'Height'), r.errors.join(' | '));
  assertClean('missing inputs', r.values);

  base = copy(golden.initial[0].input);
  base.md = null;
  base.tau = null;
  base.tinf = null;
  r = PK.initial(base);
  check('missing dose still ok', r.ok === true, r.errors.join(' | '));
  check('missing dose keeps tdd', relClose(r.values.tdd, golden.initial[0].expected.tdd, 1e-6), relDetail(r.values.tdd, golden.initial[0].expected.tdd));
  check('missing dose nulls peak', r.values.peak === null && r.values.trough === null && r.values.auc24 === null, show(r.values.peak));
  check('missing tau nulls suggestedMd', r.values.suggestedMd === null, show(r.values.suggestedMd));
  assertClean('missing dose', r.values);

  base = copy(golden.initial[0].input);
  base.tinf = 12;
  base.tau = 12;
  r = PK.initial(base);
  check('tinf >= tau flagged', r.ok === false || has(r.errors, 'Infusion'), r.errors.join(' | '));
  check('tinf >= tau nulls peak', r.values.peak === null && r.values.auc24 === null, show(r.values.peak));
  check('tinf >= tau keeps ke', relClose(r.values.ke, golden.initial[0].expected.ke, 1e-6), relDetail(r.values.ke, golden.initial[0].expected.ke));
  assertClean('tinf >= tau', r.values);

  input = revInput(golden.revision[0].input, false);
  input.trough = 40;
  r = PK.revision(input);
  check('trough >= peak flagged', r.ok === false || has(r.errors, 'trough'), 'ok=' + r.ok + ' ' + r.errors.join(' | '));
  check('trough >= peak nulls ke', r.values.ke === null, show(r.values.ke));
  assertClean('trough >= peak', r.values);

  input = revInput(golden.revision[0].input, false);
  input.troughDt = parseLocal('2026-09-28T09:00');
  r = PK.revision(input);
  check('delta t <= 0 flagged', r.ok === false || has(r.errors, 'Ke'), 'ok=' + r.ok + ' ' + r.errors.join(' | '));
  check('delta t <= 0 value', r.values.hrsPeakToTroughForKe !== null && r.values.hrsPeakToTroughForKe <= 0, show(r.values.hrsPeakToTroughForKe));
  check('delta t <= 0 nulls ke', r.values.ke === null, show(r.values.ke));
  assertClean('delta t', r.values);

  input = revInput(golden.revision[0].input, false);
  input.doseBetweenDt = parseLocal('2026-09-28T11:00');
  r = PK.revision(input);
  check('dose between after peak', has(r.errors, 'Dose between peak and trough must be before the peak'), r.errors.join(' | '));
  check('dose between after peak not ok or messaged', r.ok === false || has(r.errors, 'Dose between peak and trough must be before the peak'), '');
  check('dose between after peak nulls ke', r.values.ke === null, show(r.values.ke));
  assertClean('dose between', r.values);

  input = revInput(golden.revision[0].input, false);
  input.doseBeforeTroughDt = parseLocal('2026-09-28T20:00');
  r = PK.revision(input);
  check('dose before trough message', has(r.errors, 'Dose before trough must be before the trough'), r.errors.join(' | '));
  assertClean('dose before trough', r.values);

  input = revInput(golden.revision[0].input, false);
  delete input.peak;
  delete input.troughDt;
  r = PK.revision(input);
  check('revision missing ok false', r.ok === false, 'ok=' + r.ok);
  check('revision missing named', has(r.errors, 'Missing required inputs') && has(r.errors, 'Measured peak') && has(r.errors, 'Trough date/time'), r.errors.join(' | '));
  assertClean('revision missing', r.values);

  input = revInput(golden.revision[0].input, false);
  input.tinf = 12;
  r = PK.revision(input);
  check('revision tinf >= tau flagged', r.ok === false || has(r.errors, 'Infusion'), r.errors.join(' | '));
  assertClean('revision tinf >= tau', r.values);
  bad = [];
  badNumbers(r.values, 'values', bad);
  check('revision tinf >= tau clean repeat', bad.length === 0, bad.join(', '));
}

function testFocused(golden) {
  var r, base, pts, best, analytical, doses, i, ke, vd, dose, tau, tinf, n;
  var lastPeak, ss, atInf, cmin, input, rMs;

  check('constants', PK.KE_MATZKE === 'matzke' && PK.KE_CRCLVD === 'crclvd', '');
  check('roundTo 1942', PK.roundTo(1942, 250) === 2000, show(PK.roundTo(1942, 250)));
  check('roundTo null', PK.roundTo(null, 250) === null && PK.roundTo(undefined, 250) === null, '');
  check('roundTo half', PK.roundTo(1875, 250) === 2000, show(PK.roundTo(1875, 250)));

  r = PK.initial(golden.initial[0].input);
  check('helper ibw', relClose(PK.ibw(1, 175), r.values.ibw, 1e-12), '');
  check('helper ssPeak', relClose(PK.ssPeak(1250, 1.5, 12, r.values.ke, r.values.vd), r.values.peak, 1e-12), '');
  check('helper auc24', relClose(PK.auc24(r.values.peak, r.values.trough, 1.5, 12), r.values.auc24, 1e-12), '');
  check('numeric strings', relClose(PK.initial({
    age: '60',
    heightCm: '175',
    tbw: '80',
    sex: '1',
    scr: '1',
    targetAuc: '500',
    critIll: '0',
    keEq: 'matzke',
    manualCrcl: '',
    manualVd: null,
    md: '1250',
    tau: '12',
    tinf: '1.5'
  }).values.tdd, r.values.tdd, 1e-12), '');

  base = copy(golden.initial[0].input);
  base.critIll = 1;
  base.manualVd = null;
  r = PK.initial(base);
  check('crit ill does not replace vd', relClose(r.values.vd, 56, 1e-12) && r.values.vdBasis === '0.7 L/kg x TBW', show(r.values.vd) + ' ' + r.values.vdBasis);
  check('crit ill vd display', r.values.vdCritIll === 72, show(r.values.vdCritIll));
  check('crit ill warning number', has(r.warnings, '72'), r.warnings.join(' | '));

  r = PK.initial(golden.initial[6].input);
  check('q24 ldLowRounded', r.values.ldLowRounded === 2000, show(r.values.ldLowRounded));
  check('q24 ldHighRounded', r.values.ldHighRounded === 2750, show(r.values.ldHighRounded));

  ke = 0.1;
  vd = 40;
  dose = 1000;
  tinf = 1.5;
  tau = 12;
  pts = PK.curve([{ t: 0, amt: dose, tinf: tinf }], ke, vd, 10, 1);
  check('curve has points', pts.length > 2, 'len ' + pts.length);
  best = maxPoint(pts);
  check('curve peaks at end of infusion', Math.abs(best[0] - tinf) <= 1e-8, 't=' + best[0]);
  analytical = (dose / tinf) / (ke * vd) * (1 - Math.exp(-ke * tinf));
  check('curve peak value', relClose(best[1], analytical, 1e-9), relDetail(best[1], analytical));
  check('curve inserts tinf off grid', pointAt(pts, tinf) !== null, '');

  n = 20;
  doses = [];
  for (i = 0; i < n; i++) doses.push({ t: i * tau, amt: dose, tinf: tinf });
  pts = PK.curve(doses, ke, vd, n * tau, 1);
  lastPeak = pointAt(pts, (n - 1) * tau + tinf);
  ss = PK.ssPeak(dose, tinf, tau, ke, vd);
  check('curve last peak near ssPeak', lastPeak !== null && relClose(lastPeak[1], ss, 1e-3), lastPeak ? relDetail(lastPeak[1], ss) : 'missing point');
  assertClean('curve points', pts);

  pts = PK.ssCurve(dose, tau, tinf, ke, vd, 3, 1);
  cmin = PK.ssTrough(ss, ke, tau, tinf);
  check('ssCurve first time', pts.length > 0 && pts[0][0] === 0, pts.length ? String(pts[0][0]) : 'empty');
  check('ssCurve first is trough', pts.length > 0 && relClose(pts[0][1], cmin, 1e-9), pts.length ? relDetail(pts[0][1], cmin) : 'empty');
  atInf = pointAt(pts, tinf);
  check('ssCurve at tinf is peak', atInf !== null && relClose(atInf[1], ss, 1e-9), atInf ? relDetail(atInf[1], ss) : 'missing');
  check('ssCurve dose-start breakpoint', pointAt(pts, tau) !== null && pointAt(pts, tau + tinf) !== null, '');
  assertClean('ssCurve points', pts);

  check('curve invalid empty', PK.curve([], ke, vd, 10, 1).length === 0 && PK.curve(null, ke, vd, 10, 1).length === 0, '');
  check('curve bad ke empty', PK.curve([{ t: 0, amt: 1000, tinf: 1 }], 0, vd, 10, 1).length === 0, '');
  check('ssCurve invalid empty', PK.ssCurve(dose, tau, tau, ke, vd, 2, 1).length === 0 && PK.ssCurve(dose, tau, tinf, ke, vd, 0, 1).length === 0, '');

  input = revInput(golden.revision[0].input, false);
  r = PK.revision(input);
  rMs = PK.revision(revInput(golden.revision[0].input, true));
  check('revision accepts ms dates', relClose(rMs.values.ke, r.values.ke, 1e-12) && rMs.ok === true, relDetail(rMs.values.ke, r.values.ke));
  check('suggestedNewMd', r.values.suggestedNewMd === 1000, show(r.values.suggestedNewMd));

  base = copy(golden.initial[2].input);
  check('obese basis', PK.initial(base).values.clBasis === 'Crass (obese)' && PK.initial(base).values.crclBasis === 'AdjBW' && PK.initial(base).values.vdBasis === '0.5 L/kg x TBW (BMI >= 40)', PK.initial(base).values.clBasis);
  check('underweight basis', PK.initial(golden.initial[4].input).values.crclBasis === 'TBW', '');
  check('ibw band basis', PK.initial(golden.initial[6].input).values.crclBasis === 'IBW' && PK.initial(golden.initial[6].input).values.clBasis === 'Ke x Vd', '');
  check('crclvd basis', PK.initial(golden.initial[1].input).values.clBasis === 'CrCl', '');
  check('manual basis', PK.initial(golden.initial[5].input).values.crclBasis === 'Manual' && PK.initial(golden.initial[5].input).values.vdBasis === 'Manual', '');
}

function main() {
  var golden;
  golden = loadGolden();
  testInitialGolden(golden);
  testRevisionGolden(golden);
  testWarnings(golden);
  testErrors(golden);
  testFocused(golden);
  console.log('SUMMARY passed=' + passed + ' failed=' + failed);
  if (failed > 0) process.exit(1);
}

main();

/* Vancomycin chart-data helpers: normalizes the CCL context (cnvtrectojson shapes) into one model. ES5 / IE10. Pure, no DOM. */
(function () {
  'use strict';

  var NUM_RE = /^[-+]?(\d+\.?\d*|\.\d+)$/;
  var MAX_SCR = 5;
  var PAIR_WINDOW_MS = 36 * 3600000;

  /* ---------- generic helpers ---------- */

  function isArray(a) {
    return Object.prototype.toString.call(a) === '[object Array]';
  }

  function isObj(x) {
    return x !== null && typeof x === 'object' && !isArray(x) && typeof x.getTime !== 'function';
  }

  function hasOwn(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
  }

  function trim(s) {
    return String(s === null || s === undefined ? '' : s).replace(/^\s+|\s+$/g, '');
  }

  function normKey(k) {
    return String(k).toLowerCase().replace(/_/g, '');
  }

  function isNum(x) {
    return typeof x === 'number' && isFinite(x);
  }

  function pad2(n) {
    return (n < 10 ? '0' : '') + n;
  }

  function isDate(d) {
    return d !== null && typeof d === 'object' && typeof d.getTime === 'function' && isFinite(d.getTime());
  }

  /* ---------- dates ---------- */

  function parseDt(str) {
    var m, mo, d, y, h, mi, dt;
    if (isDate(str)) return str;
    if (typeof str !== 'string') return null;
    m = /^(\d{1,2})\/(\d{1,2})\/(\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$/.exec(trim(str));
    if (!m) return null;
    mo = parseInt(m[1], 10);
    d = parseInt(m[2], 10);
    y = parseInt(m[3], 10);
    h = m[4] === undefined ? 0 : parseInt(m[4], 10);
    mi = m[5] === undefined ? 0 : parseInt(m[5], 10);
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || y < 1900 || y > 2100) return null;
    dt = new Date(y, mo - 1, d, h, mi, 0, 0);
    if (dt.getFullYear() !== y || dt.getMonth() !== mo - 1 || dt.getDate() !== d) return null;
    return dt;
  }

  function fmtDt(date) {
    if (!isDate(date)) return '';
    return pad2(date.getMonth() + 1) + '/' + pad2(date.getDate()) + '/' + date.getFullYear() + ' ' + pad2(date.getHours()) + ':' + pad2(date.getMinutes());
  }

  function ageYears(birthDate, now) {
    var b, n, age;
    b = parseDt(birthDate);
    n = isDate(now) ? now : new Date();
    if (!b) return null;
    age = n.getFullYear() - b.getFullYear();
    if (n.getMonth() < b.getMonth() || (n.getMonth() === b.getMonth() && n.getDate() < b.getDate())) age = age - 1;
    if (age < 0) return null;
    return age;
  }

  /* ---------- cnvtrectojson shapes ---------- */

  function getKey(obj, name) {
    var want, k;
    if (obj === null || typeof obj !== 'object' || isArray(obj)) return undefined;
    want = normKey(name);
    for (k in obj) {
      if (hasOwn(obj, k) && normKey(k) === want) return obj[k];
    }
    return undefined;
  }

  function colVal(col, i) {
    if (isArray(col)) return i < col.length ? col[i] : '';
    return col;
  }

  function asList(v) {
    var out, keys, k, i, n, len, row, allNum, anyArr;
    if (v === null || v === undefined || v === '') return [];
    if (isArray(v)) return v.slice(0);
    if (!isObj(v)) return [];
    keys = [];
    for (k in v) {
      if (hasOwn(v, k)) keys.push(k);
    }
    if (!keys.length) return [];
    allNum = true;
    anyArr = false;
    for (i = 0; i < keys.length; i++) {
      if (!/^\d+$/.test(keys[i])) allNum = false;
      if (isArray(v[keys[i]])) anyArr = true;
    }
    if (allNum) {
      keys.sort(function (a, b) {
        return parseInt(a, 10) - parseInt(b, 10);
      });
      out = [];
      for (i = 0; i < keys.length; i++) out.push(v[keys[i]]);
      return out;
    }
    if (anyArr) {
      // Parallel arrays (one array per field): transpose into rows.
      len = 0;
      for (i = 0; i < keys.length; i++) {
        if (isArray(v[keys[i]]) && v[keys[i]].length > len) len = v[keys[i]].length;
      }
      out = [];
      for (n = 0; n < len; n++) {
        row = {};
        for (i = 0; i < keys.length; i++) row[keys[i]] = colVal(v[keys[i]], n);
        out.push(row);
      }
      return out;
    }
    return [v];
  }

  /* ---------- scalar conversions ---------- */

  function parseNum(resultVal) {
    var s;
    if (isNum(resultVal)) return resultVal;
    if (typeof resultVal !== 'string') return null;
    s = trim(resultVal);
    if (!NUM_RE.test(s)) return null;
    s = parseFloat(s);
    return isNum(s) ? s : null;
  }

  function freqToHours(display) {
    var s, m, n;
    if (display === null || display === undefined) return null;
    s = trim(display);
    if (s === '') return null;
    if (/\bprn\b/i.test(s) || /\bonce\b/i.test(s) || /\bunsched/i.test(s) || /\bstat\b/i.test(s) || /\bone\s*time\b/i.test(s)) return null;
    m = /\b(?:every|q)\s*(\d+(?:\.\d+)?)\s*(?:hr|hrs|hour|hours|h)\b/i.exec(s);
    if (m) {
      n = parseFloat(m[1]);
      return isNum(n) && n > 0 ? n : null;
    }
    if (/\bevery\s+other\s+day\b/i.test(s) || /\bqod\b/i.test(s)) return 48;
    m = /\b(?:every|q)\s*(\d+(?:\.\d+)?)\s*(?:days?|d)\b/i.exec(s);
    if (m) {
      n = parseFloat(m[1]) * 24;
      return isNum(n) && n > 0 ? n : null;
    }
    if (/\bbid\b/i.test(s)) return 12;
    if (/\btid\b/i.test(s)) return 8;
    if (/\bqid\b/i.test(s)) return 6;
    if (/\bdaily\b/i.test(s) || /\bqday\b/i.test(s) || /\bevery\s+day\b/i.test(s) || /\bqd\b/i.test(s)) return 24;
    return null;
  }

  function doseToMg(value, unit) {
    var n, u;
    n = parseNum(value);
    if (n === null || n < 0) return null;
    u = trim(unit).toLowerCase();
    if (u === 'mg' || u === 'milligram' || u === 'milligrams') return n;
    if (u === 'g' || u === 'gm' || u === 'gram' || u === 'grams') return n * 1000;
    return null;
  }

  function infuseToHours(value, unit) {
    var n, u;
    n = parseNum(value);
    if (n === null || n < 0) return null;
    /* Accepts hr, hrs, hour(s), h, min, mins, minute(s). */
    u = trim(unit).toLowerCase().replace(/\(s\)$/, '').replace(/\.$/, '');
    if (/^(h|hrs?|hours?)$/.test(u)) return n;
    if (/^(mins?|minutes?)$/.test(u)) return n / 60;
    return null;
  }

  function isIvRoute(route) {
    return /^iv/i.test(trim(route));
  }

  function weightKg(val, units) {
    var n, u;
    n = parseNum(val);
    if (n === null || n <= 0) return null;
    u = trim(units).toLowerCase();
    if (u === '' || u === 'kg' || u === 'kgs' || u === 'kilogram' || u === 'kilograms') return n;
    if (u === 'lb' || u === 'lbs' || u === 'pound' || u === 'pounds') return n * 0.45359237;
    if (u === 'oz' || u === 'ounce' || u === 'ounces') return n * 0.028349523;
    if (u === 'g' || u === 'gm' || u === 'gram' || u === 'grams') return n * 0.001;
    return null;
  }

  function heightCm(val, units) {
    var n, u;
    n = parseNum(val);
    if (n === null || n <= 0) return null;
    u = trim(units).toLowerCase();
    if (u === '' || u === 'cm' || u === 'centimeter' || u === 'centimeters') return n;
    if (u === 'in' || u === 'inch' || u === 'inches') return n * 2.54;
    if (u === 'm' || u === 'meter' || u === 'meters') return n * 100;
    if (u === 'ft' || u === 'foot' || u === 'feet') return n * 30.48;
    return null;
  }

  /* ---------- model ---------- */

  function str(obj, name) {
    var v = getKey(obj, name);
    if (v === undefined || v === null || typeof v === 'object') return '';
    return trim(v);
  }

  function idVal(obj, name) {
    var v = getKey(obj, name), n;
    if (v === undefined || v === null || typeof v === 'object') return null;
    n = parseNum(v);
    if (n !== null) return n;
    v = trim(v);
    return v === '' ? null : v;
  }

  function time(d) {
    return isDate(d) ? d.getTime() : null;
  }

  function sortRecent(arr, key) {
    var tagged = [], i, out = [];
    for (i = 0; i < arr.length; i++) tagged.push({ i: i, t: time(arr[i][key]), o: arr[i] });
    tagged.sort(function (a, b) {
      if (a.t === null && b.t === null) return a.i - b.i;
      if (a.t === null) return 1;
      if (b.t === null) return -1;
      if (a.t !== b.t) return b.t - a.t;
      return a.i - b.i;
    });
    for (i = 0; i < tagged.length; i++) out.push(tagged[i].o);
    return out;
  }

  function emptyModel() {
    return {
      patientName: '', fin: '', statusMsg: '', birthDate: null, ageYears: null, sex: '',
      height: null, weight: null, scr: [], levels: [], admins: [], orders: [], ldOrders: [],
      currentOrder: null, latestScr: null, bun: [], wbc: [], abx: [], cultures: []
    };
  }

  function unwrap(ctx) {
    var inner;
    if (!isObj(ctx)) return {};
    inner = getKey(ctx, 'vcctx');
    return isObj(inner) ? inner : ctx;
  }

  function sexCode(v) {
    var s = trim(v).toLowerCase();
    if (s === 'male' || s === 'm' || s === '1') return '1';
    if (s === 'female' || s === 'f' || s === '0') return '0';
    return '';
  }

  function levelType(typeStr, disp) {
    var t = trim(typeStr).toUpperCase(), d = trim(disp).toLowerCase();
    if (t === 'PEAK' || t === 'TROUGH' || t === 'RANDOM') return t;
    if (d.indexOf('peak') !== -1) return 'PEAK';
    if (d.indexOf('trough') !== -1) return 'TROUGH';
    return 'RANDOM';
  }

  function typeLabel(t) {
    return t === 'PEAK' ? 'Peak' : (t === 'TROUGH' ? 'Trough' : 'Random');
  }

  function measure(c, valName, unitName, dtName, conv) {
    var raw = str(c, valName), units = str(c, unitName), dtStr = str(c, dtName), out;
    if (raw === '') return null;
    out = { raw: raw, units: units, dt: parseDt(dtStr), dtStr: dtStr };
    out.value = conv(raw, units);
    return out;
  }

  function buildScr(c) {
    var list = asList(getKey(c, 'scr')), out = [], i, it, raw, dtStr;
    for (i = 0; i < list.length; i++) {
      it = list[i];
      if (!isObj(it)) continue;
      raw = str(it, 'resultVal');
      dtStr = str(it, 'dt');
      if (raw === '' && dtStr === '') continue;
      out.push({ value: parseNum(raw), raw: raw, units: str(it, 'units'), dt: parseDt(dtStr), dtStr: dtStr, normalcy: str(it, 'normalcy') });
    }
    return sortRecent(out, 'dt').slice(0, MAX_SCR);
  }

  /* BUN and WBC for the note: labs[*] with lab = BUN or WBC; newest first, 4 of each. */
  function buildLab(c, kind) {
    var list = asList(getKey(c, 'labs')), out = [], i, it, raw, dtStr;
    for (i = 0; i < list.length; i++) {
      it = list[i];
      if (!isObj(it) || str(it, 'lab').toUpperCase() !== kind) continue;
      raw = str(it, 'resultVal');
      dtStr = str(it, 'dt');
      if (raw === '') continue;
      out.push({ value: parseNum(raw), raw: raw, units: str(it, 'units'), dt: parseDt(dtStr), dtStr: dtStr, normalcy: str(it, 'normalcy') });
    }
    return sortRecent(out, 'dt').slice(0, 4);
  }

  function buildLevels(c) {
    var list = asList(getKey(c, 'levels')), out = [], i, it, raw, dtStr, type, disp;
    for (i = 0; i < list.length; i++) {
      it = list[i];
      if (!isObj(it)) continue;
      raw = str(it, 'resultVal');
      dtStr = str(it, 'dt');
      if (raw === '' && dtStr === '') continue;
      disp = str(it, 'eventDisp');
      type = levelType(str(it, 'levelType'), disp);
      out.push({
        type: type, label: disp !== '' ? disp : typeLabel(type), value: parseNum(raw), raw: raw,
        units: str(it, 'units'), dt: parseDt(dtStr), dtStr: dtStr, normalcy: str(it, 'normalcy')
      });
    }
    return sortRecent(out, 'dt');
  }

  /* Active antibiotic orders for the note (CCL sends them oldest start first). */
  function buildAbx(c) {
    var list = asList(getKey(c, 'abx')), out = [], i, it, mnem, startStr;
    for (i = 0; i < list.length; i++) {
      it = list[i];
      if (!isObj(it)) continue;
      mnem = str(it, 'mnemonic');
      if (mnem === '') continue;
      startStr = str(it, 'startDt');
      out.push({ mnemonic: mnem, displayLine: str(it, 'displayLine'), start: parseDt(startStr), startStr: startStr });
    }
    return out;
  }

  /* Microbiology orders for the note (newest first). */
  function buildCultures(c) {
    var list = asList(getKey(c, 'cultures')), out = [], i, it, mnem, dtStr;
    for (i = 0; i < list.length; i++) {
      it = list[i];
      if (!isObj(it)) continue;
      mnem = str(it, 'mnemonic');
      if (mnem === '') continue;
      dtStr = str(it, 'collectedDt');
      out.push({ mnemonic: mnem, dt: parseDt(dtStr), dtStr: dtStr, status: str(it, 'status'), organisms: str(it, 'organisms') });
    }
    return out;
  }

  function buildAdmins(c) {
    var list = asList(getKey(c, 'admins')), out = [], i, it, startStr, endStr, rawDose, unit, route, mg;
    for (i = 0; i < list.length; i++) {
      it = list[i];
      if (!isObj(it)) continue;
      startStr = str(it, 'startDt');
      endStr = str(it, 'endDt');
      rawDose = str(it, 'dose');
      if (startStr === '' && rawDose === '') continue;
      unit = str(it, 'doseUnit');
      mg = doseToMg(rawDose, unit);
      /* IV sets chart the sodium chloride bag on the vancomycin order, in mL.
         A known unit that is not mg or g is a diluent, not a vancomycin dose. */
      if (unit !== '' && mg === null) continue;
      route = str(it, 'route');
      out.push({
        orderId: idVal(it, 'orderId'), start: parseDt(startStr), end: parseDt(endStr), startStr: startStr, endStr: endStr,
        doseMg: mg, raw: rawDose, route: route, isIv: isIvRoute(route)
      });
    }
    return sortRecent(out, 'start');
  }

  function buildOrders(c, key) {
    var list = asList(getKey(c, key || 'orders')), out = [], i, it, mnem, disp, freq, route;
    for (i = 0; i < list.length; i++) {
      it = list[i];
      if (!isObj(it)) continue;
      mnem = str(it, 'mnemonic');
      disp = str(it, 'displayLine');
      freq = str(it, 'freq');
      if (mnem === '' && disp === '' && freq === '') continue;
      route = str(it, 'route');
      out.push({
        orderId: idVal(it, 'orderId'), mnemonic: mnem, displayLine: disp, origDt: parseDt(str(it, 'origDt')),
        doseMg: doseToMg(str(it, 'strengthDose'), str(it, 'strengthUnit')), freq: freq, tauHr: freqToHours(freq),
        tinfHr: infuseToHours(str(it, 'infuseOver'), str(it, 'infuseUnit')), route: route, isIv: isIvRoute(route),
        status: str(it, 'status')
      });
    }
    return out;
  }

  function idNum(id) {
    return isNum(id) ? id : -1;
  }

  function pickCurrentOrder(orders) {
    var best = null, i, o, ot, bt;
    for (i = 0; i < orders.length; i++) {
      o = orders[i];
      if (!o.isIv || o.tauHr === null || o.doseMg === null) continue;
      if (best === null) {
        best = o;
        continue;
      }
      ot = time(o.origDt);
      bt = time(best.origDt);
      if (ot === null) ot = -Infinity;
      if (bt === null) bt = -Infinity;
      if (ot > bt || (ot === bt && idNum(o.orderId) > idNum(best.orderId))) best = o;
    }
    return best;
  }

  function normalize(ctx) {
    var c, m, bd, h, w, i;
    m = emptyModel();
    try {
      c = unwrap(ctx);
      m.patientName = str(c, 'patientName');
      m.fin = str(c, 'fin');
      m.statusMsg = str(c, 'statusMsg');
      bd = str(c, 'birthDate');
      m.birthDate = parseDt(bd);
      m.ageYears = ageYears(m.birthDate, new Date());
      m.sex = sexCode(str(c, 'sex'));
      h = measure(c, 'heightVal', 'heightUnits', 'heightDt', heightCm);
      if (h && h.value !== null) m.height = { cm: h.value, raw: h.raw, units: h.units, dt: h.dt, dtStr: h.dtStr };
      w = measure(c, 'weightVal', 'weightUnits', 'weightDt', weightKg);
      if (w && w.value !== null) m.weight = { kg: w.value, raw: w.raw, units: w.units, dt: w.dt, dtStr: w.dtStr };
      m.scr = buildScr(c);
      m.bun = buildLab(c, 'BUN');
      m.wbc = buildLab(c, 'WBC');
      m.levels = buildLevels(c);
      m.admins = buildAdmins(c);
      m.orders = buildOrders(c);
      m.ldOrders = buildOrders(c, 'ldOrders');
      m.currentOrder = pickCurrentOrder(m.orders);
      m.abx = buildAbx(c);
      m.cultures = buildCultures(c);
      for (i = 0; i < m.scr.length; i++) {
        if (m.scr[i].value !== null) {
          m.latestScr = m.scr[i];
          break;
        }
      }
    } catch (e) {
      return emptyModel();
    }
    return m;
  }

  /* ---------- pairing ---------- */

  function lastAdminBefore(admins, date) {
    var list, d, best = null, i, a, t, bt = null;
    d = parseDt(date);
    if (!d) return null;
    list = asList(admins);
    for (i = 0; i < list.length; i++) {
      a = list[i];
      if (!a || a.isIv !== true || !isDate(a.start)) continue;
      t = a.start.getTime();
      if (t >= d.getTime()) continue;
      if (bt === null || t > bt) {
        best = a;
        bt = t;
      }
    }
    return best;
  }

  function numericLevels(levels, type) {
    var out = [], i, l;
    for (i = 0; i < levels.length; i++) {
      l = levels[i];
      if (l && l.type === type && isNum(l.value)) out.push(l);
    }
    return out;
  }

  function autoPair(model) {
    var res = { peak: null, trough: null, doseBeforePeak: null, doseBeforeTrough: null, notes: [] };
    var levels, admins, peaks, troughs, i, gap, best, bestGap;
    try {
      if (!model || typeof model !== 'object') return res;
      levels = asList(model.levels);
      admins = asList(model.admins);
      peaks = numericLevels(levels, 'PEAK');
      troughs = numericLevels(levels, 'TROUGH');
      if (peaks.length) res.peak = peaks[0];
      if (res.peak && isDate(res.peak.dt)) {
        best = null;
        bestGap = null;
        for (i = 0; i < troughs.length; i++) {
          if (!isDate(troughs[i].dt)) continue;
          gap = Math.abs(troughs[i].dt.getTime() - res.peak.dt.getTime());
          if (gap <= PAIR_WINDOW_MS && (bestGap === null || gap < bestGap)) {
            best = troughs[i];
            bestGap = gap;
          }
        }
        res.trough = best;
      } else if (res.peak) {
        res.notes.push('The peak has no collection time, so a trough could not be paired with it.');
      } else if (troughs.length) {
        res.trough = troughs[0];
      }
      if (res.peak) {
        res.doseBeforePeak = lastAdminBefore(admins, res.peak.dt);
        if (!res.doseBeforePeak) res.notes.push('No IV vancomycin administration was found before the peak.');
      }
      if (res.trough) {
        res.doseBeforeTrough = lastAdminBefore(admins, res.trough.dt);
        if (!res.doseBeforeTrough) res.notes.push('No IV vancomycin administration was found before the trough.');
      }
      if (res.peak && res.doseBeforePeak && isDate(res.doseBeforePeak.end) && isDate(res.peak.dt)) {
        if (res.peak.dt.getTime() < res.doseBeforePeak.end.getTime()) {
          res.notes.push('The peak was drawn before the infusion of its dose ended (' + fmtDt(res.doseBeforePeak.end) + ').');
        }
      }
    } catch (e) {
      return res;
    }
    return res;
  }

  function regimen(model) {
    var cur, tdd;
    try {
      cur = model && model.currentOrder;
      if (!cur || !isNum(cur.doseMg) || !isNum(cur.tauHr) || cur.tauHr <= 0) return null;
      tdd = Math.round(cur.doseMg * 24 / cur.tauHr * 10) / 10;
      return { doseMg: cur.doseMg, tauHr: cur.tauHr, tinfHr: isNum(cur.tinfHr) ? cur.tinfHr : null, tdd: tdd };
    } catch (e) {
      return null;
    }
  }

  var api = {
    parseDt: parseDt,
    fmtDt: fmtDt,
    asList: asList,
    getKey: getKey,
    ageYears: ageYears,
    freqToHours: freqToHours,
    doseToMg: doseToMg,
    infuseToHours: infuseToHours,
    isIvRoute: isIvRoute,
    weightKg: weightKg,
    heightCm: heightCm,
    parseNum: parseNum,
    normalize: normalize,
    lastAdminBefore: lastAdminBefore,
    autoPair: autoPair,
    regimen: regimen
  };

  if (typeof window !== 'undefined') window.PhaVancChart = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})();

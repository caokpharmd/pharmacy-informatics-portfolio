/* Vancomycin AUC calculator UI. ES5 / IE10 document mode. Source is pure ASCII. */
var PhaVancUI = (function () {
  'use strict';

  var DASH = '&ndash;';
  var DT_HINT = 'MM/DD/YYYY HH:MM';
  var NUM_RE = /^[-+]?(\d+\.?\d*|\.\d+)$/;
  var C_PEAK = '#b5651d';
  var C_TROUGH = '#6a4c93';
  var C_TARGET = '#777777';
  var C_CUR = '#1f6fb5';
  var C_NEW = '#2e9e4f';
  var AUC_NOTE = 'First-order PK may underestimate AUC; use caution aiming for higher AUC';
  var TROUGH_NOTE = 'Target trough ≥10 mcg/mL to prevent resistance';
  var PICK_HINT = 'Use the buttons to copy a level or dose time into the inputs above.';

  var $ = window.jQuery;
  var tabs = [];
  var activeIdx = 0;
  var tipEl = null;
  var ctx = {};
  var model = null;
  var pair = null;
  var reg = null;
  var chartOn = false;
  var pre = {
    age: '', sex: '', height: '', weight: '', scr: '', md: '', tau: '', tinf: '', tdd: '',
    peak: '', peakDt: '', trough: '', troughDt: '', doseBetweenDt: '', doseBeforeTroughDt: ''
  };

  /* ---------- generic helpers ---------- */

  function trim(s) {
    return String(s === null || s === undefined ? '' : s).replace(/^\s+|\s+$/g, '');
  }

  function esc(s) {
    return String(s === null || s === undefined ? '' : s)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function isNum(x) {
    return typeof x === 'number' && isFinite(x);
  }

  function fmt(x, d) {
    var s;
    if (!isNum(x)) return DASH;
    s = x.toFixed(d);
    if (/^-0(\.0+)?$/.test(s)) s = s.substring(1);
    return s;
  }

  function pad2(n) {
    return (n < 10 ? '0' : '') + n;
  }

  function fmtDt(d) {
    if (!d || typeof d.getTime !== 'function' || !isFinite(d.getTime())) return DASH;
    return pad2(d.getMonth() + 1) + '/' + pad2(d.getDate()) + '/' + d.getFullYear() + ' ' + pad2(d.getHours()) + ':' + pad2(d.getMinutes());
  }

  function toNum(s) {
    var n;
    if (s === '' || s === null || s === undefined) return null;
    n = parseFloat(s);
    return isFinite(n) ? n : null;
  }

  function parseDt(s) {
    var m, mo, d, y, h, mi, dt;
    m = /^(\d{1,2})\/(\d{1,2})\/(\d{2}|\d{4})\s+(\d{1,2}):(\d{2})$/.exec(trim(s));
    if (!m) return null;
    mo = parseInt(m[1], 10);
    d = parseInt(m[2], 10);
    y = parseInt(m[3], 10);
    h = parseInt(m[4], 10);
    mi = parseInt(m[5], 10);
    if (m[3].length === 2) y = 2000 + y;
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || y < 1900 || y > 2100) return null;
    dt = new Date(y, mo - 1, d, h, mi);
    if (dt.getFullYear() !== y || dt.getMonth() !== mo - 1 || dt.getDate() !== d) return null;
    return dt;
  }

  function hasOwn(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
  }

  function isObj(x) {
    return x !== null && typeof x === 'object' && Object.prototype.toString.call(x) !== '[object Array]';
  }

  /* ---------- context lookup (cnvtrectojson shapes) ---------- */

  function normKey(k) {
    return String(k).toLowerCase().replace(/_/g, '');
  }

  function ctxFind(obj, name) {
    var want, k;
    if (!isObj(obj)) return undefined;
    want = normKey(name);
    for (k in obj) {
      if (hasOwn(obj, k) && normKey(k) === want) return obj[k];
    }
    return undefined;
  }

  function unwrapCtx(c) {
    var inner;
    if (!isObj(c)) return {};
    inner = ctxFind(c, 'vcctx');
    return isObj(inner) ? inner : c;
  }

  function ctxStr(name) {
    var v = ctxFind(ctx, name);
    if (v === undefined || v === null || typeof v === 'object') return '';
    return trim(v);
  }

  function ctxNum(name) {
    var v = ctxStr(name), n;
    if (!NUM_RE.test(v)) return '';
    n = parseFloat(v);
    if (!isFinite(n)) return '';
    return String(Math.round(n * 1000) / 1000);
  }

  function ctxSex() {
    var v = ctxStr('sex').toLowerCase();
    if (v === 'm' || v === 'male') return '1';
    if (v === 'f' || v === 'female') return '0';
    if (NUM_RE.test(v)) {
      if (parseFloat(v) === 1) return '1';
      if (parseFloat(v) === 0) return '0';
    }
    return '';
  }

  /* ---------- chart data (PhaVancChart model) ---------- */

  function roundStr(x, d) {
    var p = Math.pow(10, d);
    return String(Math.round(x * p) / p);
  }

  function dtText(d, s) {
    return window.PhaVancChart.fmtDt(d) || trim(s);
  }

  function modelOr(x, d, flatName) {
    return isNum(x) ? roundStr(x, d) : ctxNum(flatName);
  }

  function hasChartData() {
    return model.patientName !== '' || model.fin !== '' || !!model.weight || !!model.height || model.birthDate !== null ||
      model.scr.length > 0 || model.levels.length > 0 || model.admins.length > 0 || model.orders.length > 0;
  }

  /* Enteral routes; a vancomycin loading dose is never oral. */
  function isEnteralRoute(route) {
    return /^(po|oral|by mouth|ng|og|ngt|peg|enteral|feeding|g[ -]?tube|j[ -]?tube|nasogastric|orogastric|gastrostomy|jejunostomy)\b/i.test(trim(route));
  }

  /* Newest vancomycin Once order (ldOrders is newest first), not enteral, charted or not.
     Dose and infusion time come from the order details. */
  function findLoadingDose() {
    var i, o, list = model.ldOrders || [];
    for (i = 0; i < list.length; i++) {
      o = list[i];
      if (!/\bonce\b/i.test(o.freq || '')) continue;
      if (isEnteralRoute(o.route) || !isNum(o.doseMg) || o.doseMg <= 0) continue;
      return o;
    }
    return null;
  }

  function buildPre() {
    var p = pair, out, ld;
    out = {
      age: isNum(model.ageYears) ? String(model.ageYears) : ctxNum('ageYears'),
      sex: model.sex || ctxSex(),
      height: modelOr(model.height ? model.height.cm : null, 1, 'heightCm'),
      weight: modelOr(model.weight ? model.weight.kg : null, 3, 'weightKg'),
      scr: modelOr(model.latestScr ? model.latestScr.value : null, 3, 'scr'),
      md: '', tau: '', tinf: '', tdd: '',
      peak: '', peakDt: '', trough: '', troughDt: '', doseBetweenDt: '', doseBeforeTroughDt: '',
      ldDose: '', ldTinf: '', ldDt: '', ldRoute: '', ldStatus: ''
    };
    ld = findLoadingDose();
    if (ld) {
      out.ldDose = roundStr(ld.doseMg, 1);
      out.ldTinf = isNum(ld.tinfHr) ? roundStr(ld.tinfHr, 2) : '';
      out.ldDt = isDateObj(ld.origDt) ? fmtDt(ld.origDt) : '';
      out.ldRoute = trim(ld.route);
      out.ldStatus = trim(ld.status);
    }
    if (reg) {
      out.md = roundStr(reg.doseMg, 1);
      out.tau = roundStr(reg.tauHr, 2);
      out.tinf = isNum(reg.tinfHr) ? roundStr(reg.tinfHr, 2) : '';
      out.tdd = roundStr(reg.tdd, 1);
    }
    if (p && p.peak) {
      out.peak = roundStr(p.peak.value, 3);
      out.peakDt = dtText(p.peak.dt, p.peak.dtStr);
    }
    if (p && p.trough) {
      out.trough = roundStr(p.trough.value, 3);
      out.troughDt = dtText(p.trough.dt, p.trough.dtStr);
    }
    if (p && p.doseBeforePeak) out.doseBetweenDt = dtText(p.doseBeforePeak.start, p.doseBeforePeak.startStr);
    if (p && p.doseBeforeTrough) out.doseBeforeTroughDt = dtText(p.doseBeforeTrough.start, p.doseBeforeTrough.startStr);
    return out;
  }

  function charted(dtStr) {
    return dtStr ? ' charted ' + dtStr : '';
  }

  function measureNote(label, m, converted, flat, unit, d) {
    var s;
    if (m) {
      s = label + ' ' + m.raw + (m.units ? ' ' + m.units : '');
      if (m.units && m.units.toLowerCase() !== unit) s += ' (' + roundStr(converted, d) + ' ' + unit + ')';
      return s + charted(m.dtStr);
    }
    if (flat) return label + ' ' + flat + ' ' + unit + ' (from context)';
    return label + ' not charted';
  }

  function sourceNotes() {
    var lines = [], sc = model.latestScr, cur = model.currentOrder, s;
    if (isNum(model.ageYears)) lines.push('Age: ' + model.ageYears + ' years (birth date ' + ctxStr('birthDate') + ')');
    else if (pre.age) lines.push('Age: ' + pre.age + ' years (from context)');
    else lines.push('Age not available (no birth date charted)');
    lines.push('Sex: ' + (pre.sex === '1' ? 'male' : (pre.sex === '0' ? 'female' : 'not charted')));
    lines.push(measureNote('Height: ', model.height, model.height ? model.height.cm : null, pre.height, 'cm', 1));
    lines.push(measureNote('Weight: ', model.weight, model.weight ? model.weight.kg : null, pre.weight, 'kg', 3));
    if (sc) lines.push('SCr: ' + sc.raw + (sc.units ? ' ' + sc.units : '') + ' collected ' + (sc.dtStr || 'time unknown'));
    else if (pre.scr) lines.push('SCr: ' + pre.scr + ' mg/dL (from context)');
    else lines.push('SCr not charted');
    if (cur && reg) {
      s = 'Regimen from active order: ' + roundStr(reg.doseMg, 1) + ' mg ' + (cur.freq || ('every ' + roundStr(reg.tauHr, 2) + ' h'));
      s += isNum(reg.tinfHr) ? ', infuse over ' + roundStr(reg.tinfHr, 2) + ' h' : ', infusion time not specified';
      lines.push(s);
    } else {
      lines.push('No active IV vancomycin order with a scheduled interval; regimen left blank');
    }
    if (pre.ldDose) {
      lines.push('Loading dose from Once order: ' + pre.ldDose + ' mg' + (pre.ldRoute ? ' ' + pre.ldRoute : '') +
        (pre.ldTinf ? ', infuse over ' + pre.ldTinf + ' h' : ', infusion time not specified') +
        (pre.ldDt ? ', ordered ' + pre.ldDt : '') + (pre.ldStatus ? ' (' + pre.ldStatus + ')' : ''));
    } else {
      lines.push('No vancomycin Once order found; loading dose left blank');
    }
    return lines;
  }

  function sourceNotesHtml() {
    var lines = sourceNotes(), h = '<div class="vcSubTitle">From chart</div><ul class="vcSrc">', i;
    for (i = 0; i < lines.length; i++) h += '<li>' + esc(lines[i]) + '</li>';
    return h + '</ul>';
  }

  function scrTableHtml() {
    var h = '<div class="vcSubTitle">Recent SCr</div>', i, s;
    if (!model.scr.length) return h + '<div class="vcNote">No serum creatinine results found.</div>';
    h += '<table class="vcTable"><tr><th>SCr</th><th>Units</th><th>Collected</th></tr>';
    for (i = 0; i < model.scr.length; i++) {
      s = model.scr[i];
      h += '<tr><td class="vcRes">' + esc(s.raw) + '</td><td>' + esc(s.units) + '</td><td>' + esc(dtText(s.dt, s.dtStr)) + '</td></tr>';
    }
    return h + '</table>';
  }

  function orderSummaryHtml() {
    var cur = model.currentOrder;
    if (!cur) return '';
    return '<div class="vcChartNote"><b>Active order:</b> ' + esc(cur.mnemonic) +
      (cur.displayLine ? ' &ndash; ' + esc(cur.displayLine) : '') + '</div>';
  }

  function pairNotesHtml() {
    var h = '', i;
    if (!pair || !pair.notes.length) return '';
    h = '<ul class="vcWarns">';
    for (i = 0; i < pair.notes.length; i++) h += '<li>' + esc(pair.notes[i]) + '</li>';
    return h + '</ul>';
  }

  function pickBtn(act, i, label, enabled) {
    return '<button type="button" class="vcBtn vcBtnSm vcPick" data-act="' + act + '" data-idx="' + i + '"' +
      (enabled ? '' : ' disabled="disabled"') + '>' + label + '</button> ';
  }

  function levelsTableHtml(P) {
    var h, i, l, ok;
    if (!model.levels.length) return '';
    h = '<table class="vcTable"><tr><th>Type</th><th>Result</th><th>Units</th><th>Collected</th><th>Use as</th><th>Currently used as</th></tr>';
    for (i = 0; i < model.levels.length; i++) {
      l = model.levels[i];
      ok = isNum(l.value);
      h += '<tr id="' + P + '_lv_' + i + '"><td>' + esc(l.label) + '</td><td class="vcRes">' + esc(l.raw) + '</td><td>' + esc(l.units) +
        '</td><td>' + esc(dtText(l.dt, l.dtStr)) + '</td><td class="vcAct">' + pickBtn('peak', i, 'Use as peak', ok) +
        pickBtn('trough', i, 'Use as trough', ok) + '</td><td class="vcUsed" id="' + P + '_lvUsed_' + i + '"></td></tr>';
    }
    return h + '</table>';
  }

  function adminsTableHtml(P) {
    var h, i, a;
    if (!model.admins.length) return '';
    h = '<div class="vcScroll"><table class="vcTable"><tr><th>Start</th><th>End</th><th>Dose (mg)</th><th>Route</th><th>Use as</th><th>Currently used as</th></tr>';
    for (i = 0; i < model.admins.length; i++) {
      a = model.admins[i];
      h += '<tr id="' + P + '_ad_' + i + '"' + (a.isIv ? '' : ' class="vcMuted"') + '><td>' + esc(dtText(a.start, a.startStr)) + '</td><td>' +
        esc(dtText(a.end, a.endStr)) + '</td><td class="vcRes">' + (isNum(a.doseMg) ? esc(roundStr(a.doseMg, 1)) : esc(a.raw)) + '</td><td>' +
        esc(a.route) + (a.isIv ? '' : ' (not IV)') + '</td><td class="vcAct">';
      if (a.isIv && isDateObj(a.start)) h += pickBtn('dosePeak', i, 'Dose before peak', true) + pickBtn('doseTrough', i, 'Dose before trough', true);
      h += '</td><td class="vcUsed" id="' + P + '_adUsed_' + i + '"></td></tr>';
    }
    return h + '</table></div>';
  }

  function isDateObj(d) {
    return !!d && typeof d.getTime === 'function' && isFinite(d.getTime());
  }

  function sameDt(a, b) {
    return isDateObj(a) && isDateObj(b) && a.getTime() === b.getTime();
  }

  /* ---------- markup helpers ---------- */

  function tIn(id, ph, cls) {
    return '<input type="text" id="' + id + '" class="vcIn' + (cls ? ' ' + cls : '') + '" autocomplete="off"' +
      (ph ? ' placeholder="' + ph + '"' : '') + '/>';
  }

  function sel(id, opts) {
    var i, h = '<select id="' + id + '" class="vcSel">';
    for (i = 0; i < opts.length; i++) {
      h += '<option value="' + opts[i][0] + '">' + opts[i][1] + '</option>';
    }
    return h + '</select>';
  }

  function fRow(id, label, control, help) {
    return '<div class="vcRow vcClear"><label for="' + id + '">' + label + '</label><div class="vcCtl">' + control +
      (help ? '<span class="vcHelp">' + help + '</span>' : '') +
      '<span class="vcFieldErr" id="' + id + '_e"></span></div></div>';
  }

  function sec(title, body) {
    return '<div class="vcSection"><div class="vcSecTitle">' + title + '</div><div class="vcSecBody">' + body + '</div></div>';
  }

  function vRow(label, id, extraHtml, trId) {
    return '<tr' + (trId ? ' id="' + trId + '"' : '') + '><td>' + label + '</td><td class="vcNum" id="' + id + '">' + DASH + '</td>' +
      (extraHtml === undefined ? '' : '<td>' + extraHtml + '</td>') + '</tr>';
  }

  function setHtml(map) {
    var k;
    for (k in map) {
      if (hasOwn(map, k)) $('#' + k).html(map[k]);
    }
  }

  function aucBadge(x) {
    var cls;
    if (!isNum(x)) return DASH;
    if (x < 400 || x > 600) cls = 'vcBadgeRed';
    else cls = 'vcBadgeGreen';
    return '<span class="vcBadge ' + cls + '">' + fmt(x, 0) + '</span>';
  }

  /* Red when under 10. A trough of 10 or more stays plain text. */
  function troughBadge(x) {
    if (!isNum(x)) return DASH;
    if (x < 10) return '<span class="vcBadge vcBadgeRed">' + fmt(x, 1) + '</span>';
    return fmt(x, 1);
  }

  function niceMax(m) {
    var x = Math.ceil(m * 1.1 / 5) * 5;
    return x < 15 ? 15 : x;
  }

  function swatch(color, label) {
    return '<span class="vcLegItem"><span class="vcSwatch" style="background-color:' + color + '"></span>' + label + '</span>';
  }

  /* A horizontal guide as its own series. Flot paints y-axis gridlines after
     grid markings, so a marking at a tick value (10 is a tick on most scales)
     is covered and vanishes. The scale changes with dose and interval. */
  function refLine(y, xmax, color) {
    return {
      data: [[0, y], [xmax, y]],
      color: color,
      lines: { show: true, lineWidth: 1 },
      shadowSize: 0,
      hoverable: false,
      reference: true
    };
  }

  /* ---------- form reading ---------- */

  function setFieldErr(id, msg) {
    $('#' + id).toggleClass('vcInvalid', !!msg);
    $('#' + id + '_e').text(msg || '');
  }

  function readForm(prefix, nums, sels, dts) {
    var f = {}, sig = [], i, id, raw, d;
    for (i = 0; i < nums.length; i++) {
      id = prefix + '_' + nums[i];
      raw = trim($('#' + id).val());
      if (raw === '' || NUM_RE.test(raw)) {
        f[nums[i]] = raw;
        setFieldErr(id, '');
      } else {
        f[nums[i]] = '';
        setFieldErr(id, 'Enter a number');
      }
      sig.push(raw);
    }
    for (i = 0; i < sels.length; i++) {
      raw = $('#' + prefix + '_' + sels[i]).val() || '';
      f[sels[i]] = raw;
      sig.push(raw);
    }
    for (i = 0; i < dts.length; i++) {
      id = prefix + '_' + dts[i];
      raw = trim($('#' + id).val());
      if (raw === '') {
        f[dts[i]] = null;
        setFieldErr(id, '');
      } else {
        d = parseDt(raw);
        f[dts[i]] = d;
        setFieldErr(id, d ? '' : 'Use ' + DT_HINT);
      }
      sig.push(raw);
    }
    f._sig = sig.join('|');
    return f;
  }

  function allBlank(f, names) {
    var i;
    for (i = 0; i < names.length; i++) {
      if (f[names[i]] !== '' && f[names[i]] !== null) return false;
    }
    return true;
  }

  /* Shown under the input, not in the banner at the top of the tab. */
  var FIELD_VALIDATIONS = [
    ['Serum creatinine must be greater than 0.', 'scr'],
    ['Height must be greater than 0.', 'height'],
    ['Total body weight must be greater than 0.', 'tbw'],
    ['Infusion time must be shorter than the dosing interval.', 'tinf'],
    ['Infusion time must be greater than 0.', 'tinf'],
    ['Dosing interval must be greater than 0.', 'tau'],
    ['Sex must be 1 (male) or 0 (female).', 'sex'],
    ['Ke equation must be matzke or crclvd.', 'keEq'],
    ['Measured trough must be lower than the measured peak.', 'trough'],
    ['Measured trough must be greater than 0.', 'trough'],
    ['Measured peak must be greater than 0.', 'peak'],
    ['Dose between peak and trough must be before the peak', 'doseBetweenDt'],
    ['Dose before trough must be before the trough', 'doseBeforeTroughDt'],
    ['Time from peak to trough used for Ke must be greater than 0.', 'hrsBetween'],
    ['New infusion time must be shorter than the new dosing interval.', 'newTinf']
  ];

  function fieldForValidation(msg) {
    var i;
    for (i = 0; i < FIELD_VALIDATIONS.length; i++) {
      if (FIELD_VALIDATIONS[i][0] === msg) return FIELD_VALIDATIONS[i][1];
    }
    return '';
  }

  function applyFieldValidations(prefix, errors) {
    var grouped = {}, i, field, id, cur, parts;
    for (i = 0; i < FIELD_VALIDATIONS.length; i++) grouped[FIELD_VALIDATIONS[i][1]] = [];
    for (i = 0; i < errors.length; i++) {
      field = fieldForValidation(errors[i]);
      if (field) grouped[field].push(errors[i]);
    }
    for (field in grouped) {
      if (!hasOwn(grouped, field)) continue;
      id = prefix + '_' + field;
      if (!$('#' + id + '_e').length) continue;
      cur = $('#' + id + '_e').text();
      if (cur === 'Enter a number' || cur.indexOf('Use ') === 0) continue;
      parts = grouped[field];
      setFieldErr(id, parts.length ? parts.join(' ') : '');
    }
  }

  function renderMsgs(id, res, empty, emptyText, showMissing) {
    var h = '', i, e, miss = '', errs = [];
    applyFieldValidations(id.replace(/_msgs$/, ''), res && res.errors ? res.errors : []);
    if (empty) {
      if (emptyText) h = '<div class="vcPrompt">' + emptyText + '</div>';
    } else {
      for (i = 0; i < res.errors.length; i++) {
        e = res.errors[i];
        if (/^Missing required inputs:/.test(e)) miss = e.replace(/^Missing required inputs:\s*/, '');
        else if (!fieldForValidation(e)) errs.push(e);
      }
      if (errs.length) {
        h += '<ul class="vcErrors">';
        for (i = 0; i < errs.length; i++) h += '<li>' + esc(errs[i]) + '</li>';
        h += '</ul>';
      }
      if (miss && showMissing !== false) h += '<div class="vcPrompt">Still needed: ' + esc(miss) + '</div>';
      if (res.warnings.length) {
        h += '<ul class="vcWarns">';
        for (i = 0; i < res.warnings.length; i++) h += '<li>' + esc(res.warnings[i]) + '</li>';
        h += '</ul>';
      }
    }
    $('#' + id).html(h);
  }

  /* ---------- charts ---------- */

  function bindTip($plot, withLabel) {
    function hide() {
      $(tipEl).hide();
    }
    $plot.bind('plothover', function (ev, pos, item) {
      var txt;
      if (!item || (item.series && item.series.reference)) {
        hide();
        return;
      }
      txt = 't = ' + item.datapoint[0].toFixed(2) + ' h, C = ' + item.datapoint[1].toFixed(1) + ' mcg/mL';
      if (withLabel && item.series && item.series.label) txt += ' (' + item.series.label + ')';
      $(tipEl).text(txt).css({ top: item.pageY + 12, left: item.pageX + 12 }).show();
    });
    $plot.bind('mouseleave', hide);
  }

  function chartMessage(ids, msg) {
    $('#' + ids.wrap).addClass('vcHidden');
    $('#' + ids.msg).text(msg).removeClass('vcHidden');
  }

  function chartDraw(ids, cfg, legend) {
    var $plot;
    $('#' + ids.msg).addClass('vcHidden');
    $('#' + ids.wrap).removeClass('vcHidden');
    $('#' + ids.legend).html(cfg.legendHtml);
    $plot = $('#' + ids.plot);
    if (!$.plot) {
      chartMessage(ids, 'Chart library did not load.');
      return;
    }
    $.plot($plot, cfg.series, {
      series: { lines: { show: true, lineWidth: 2 }, points: { show: false }, shadowSize: 0 },
      xaxis: { min: 0, max: cfg.xmax, tickSize: cfg.tickSize || null, tickDecimals: cfg.tickSize ? 0 : null },
      yaxis: { min: 0, max: cfg.ymax },
      grid: {
        hoverable: true,
        autoHighlight: true,
        mouseActiveRadius: 12,
        borderWidth: 1,
        borderColor: '#cccccc',
        tickColor: '#eeeeee',
        backgroundColor: '#ffffff',
        markings: cfg.markings
      },
      legend: { show: legend, position: 'ne' }
    });
  }

  function seriesMax(arr, m) {
    var i;
    for (i = 0; i < arr.length; i++) {
      if (isNum(arr[i][1]) && arr[i][1] > m) m = arr[i][1];
    }
    return m;
  }

  function debounce(fn, ms) {
    var timer = null;
    return function () {
      if (timer) clearTimeout(timer);
      timer = setTimeout(function () {
        timer = null;
        fn();
      }, ms);
    };
  }

  function wireEquationToggle(btnId, boxId) {
    $('#' + btnId).bind('click', function () {
      var $box = $('#' + boxId), open = $box.hasClass('vcHidden');
      $box.toggleClass('vcHidden', !open);
      $(this).text(open ? 'Hide equations' : 'Show equations');
    });
  }

  /* ---------- draft note (standard clinical note, RTF) ---------- */

  var lastNoteEventId = 0;

  /* Note values are plain ASCII text (PhaVancNote escapes them), so no HTML entities here. */
  function nv(x, d, unit) {
    return isNum(x) ? roundStr(x, d) + (unit ? ' ' + unit : '') : 'not calculated';
  }

  function sv(s, unit) {
    s = trim(s);
    return s ? s + (unit ? ' ' + unit : '') : 'not entered';
  }

  function dv(d) {
    return isDateObj(d) ? fmtDt(d) : 'not entered';
  }

  function basisTxt(b) {
    return b ? ' (' + b + ')' : '';
  }

  function sexTxt(s) {
    return s === '1' ? 'Male' : (s === '0' ? 'Female' : 'not entered');
  }

  function regimenTxt(md, tau, tinf) {
    if (!trim(md) || !trim(tau)) return 'not entered';
    return trim(md) + ' mg every ' + trim(tau) + ' h' + (trim(tinf) ? ', infused over ' + trim(tinf) + ' h' : '');
  }

  /* ---- note chart sections (layout of the pharmacy Vancomycin smart template) ---- */

  var MON = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

  function noteDt(d, s) {
    return isDateObj(d) ? fmtDt(d) : (trim(s) || 'time unknown');
  }

  function monDay(d, s) {
    return isDateObj(d) ? MON[d.getMonth()] + ' ' + pad2(d.getDate()) : trim(s);
  }

  /* A normalcy other than normal (Low, High, Critical, ...) shows in red. */
  function isFlagged(n) {
    n = trim(n);
    return n !== '' && !/^(n|nl|normal)$/i.test(n);
  }

  function resultCell(raw, units, normalcy) {
    return { t: trim(raw) + (trim(units) ? ' ' + trim(units) : '') + (trim(normalcy) ? ' ' + trim(normalcy) : ''), flag: isFlagged(normalcy) };
  }

  /* Day 1 is the start date. */
  function therapyDay(start) {
    var a, b;
    if (!isDateObj(start)) return '';
    a = new Date(start.getFullYear(), start.getMonth(), start.getDate()).getTime();
    b = new Date();
    b = new Date(b.getFullYear(), b.getMonth(), b.getDate()).getTime();
    return b >= a ? 'Day ' + (Math.round((b - a) / 86400000) + 1) : '';
  }

  function levelBlocks(type, title) {
    var rows = [], i, l, out = [{ sub: title }];
    for (i = 0; i < model.levels.length; i++) {
      l = model.levels[i];
      if (l.type !== type) continue;
      rows.push([l.label, resultCell(l.raw, l.units, l.normalcy), noteDt(l.dt, l.dtStr)]);
    }
    out.push({ table: { head: ['Event Name', 'Event Result', 'Date/Time'], rows: rows, widths: [0.4, 0.3, 0.3] } });
    return out;
  }

  /* One lab row: name, then the 4 newest results "value (MON DD)", newest first. */
  function labRow(name, list) {
    var row = [name], i, s;
    for (i = 0; i < list.length && i < 4; i++) {
      s = list[i];
      row.push({ t: (isFlagged(s.normalcy) ? s.normalcy + ' ' : '') + s.raw + ' (' + monDay(s.dt, s.dtStr) + ')', flag: isFlagged(s.normalcy) });
    }
    if (row.length === 1) row.push('No results on this encounter');
    while (row.length < 5) row.push('');
    return row;
  }

  /* data from tab.noteData(): { title, targetAuc, sections: [{ title, rows, plain }] }
     plain sections (regimens) print as stand-alone "Label: value" lines, the rest as tables. */
  function noteBlocks(data) {
    var b = [], i, j, a, c, cur = model.currentOrder, rows, day, ord;
    b.push({ h: 'Vancomycin' });

    b.push({ sub: 'Current prescribed antibiotics and days of therapy:' });
    rows = [];
    for (i = 0; i < model.abx.length; i++) {
      a = model.abx[i];
      day = therapyDay(a.start);
      rows.push([a.mnemonic, a.displayLine || '', day]);
    }
    b.push({ table: { head: ['Antibiotic', 'Order details', 'Therapy day'], rows: rows,
      widths: [0.22, 0.63, 0.15], empty: 'No active antibiotic orders found.' } });
    b.push({ gap: true });

    b.push({ sub: 'Current Vancomycin Regimen:' });
    ord = cur || model.orders[0];
    b.push({ p: ord ? ord.mnemonic + (ord.displayLine ? ' - ' + ord.displayLine : '') : 'No active vancomycin order.' });
    b.push({ kv: [['Indication', '______']] });
    b.push({ gap: true });

    b = b.concat(levelBlocks('PEAK', 'Vancomycin Peak Level(s)'));
    b = b.concat(levelBlocks('TROUGH', 'Vancomycin Trough Levels'));
    b = b.concat(levelBlocks('RANDOM', 'Vancomycin Random Levels'));
    b.push({ gap: true });

    b.push({ sub: 'Cultures:' });
    rows = [];
    for (i = 0; i < model.cultures.length; i++) {
      c = model.cultures[i];
      rows.push([c.mnemonic, noteDt(c.dt, c.dtStr), c.status, c.organisms || 'None reported']);
    }
    b.push({ table: { head: ['Culture', 'Collected', 'Status', 'Organism(s)'], rows: rows, widths: [0.3, 0.2, 0.15, 0.35] } });
    b.push({ gap: true });

    b.push({ sub: 'Labs (last four charted values, newest first):' });
    b.push({ table: { head: ['Lab', 'Result 1', 'Result 2', 'Result 3', 'Result 4'],
      rows: [labRow('Cr', model.scr), labRow('BUN', model.bun || []), labRow('WBC', model.wbc || [])],
      widths: [0.12, 0.22, 0.22, 0.22, 0.22] } });
    b.push({ gap: true });

    b.push({ sub: data.title });
    for (i = 0; i < data.sections.length; i++) {
      if (!data.sections[i].rows.length) continue;
      if (data.sections[i].plain) {
        b.push({ sub: data.sections[i].title + ':' });
        for (j = 0; j < data.sections[i].rows.length; j++) b.push({ kv: [data.sections[i].rows[j]] });
      }
      else b.push({ table: { head: [data.sections[i].title, 'Value'], rows: data.sections[i].rows, widths: [0.35, 0.65] } });
    }
    b.push({ gap: true });
    b.push({ sub: 'Assessment/Plan:' });
    b.push({ gap: true });
    return b;
  }

  /* Bottom of each tab: Show equations, Reset and Create draft note on one row. */
  function bottomBar(P, eqInner) {
    return '<div class="vcClear"><button type="button" class="vcBtn vcEqBtn" id="' + P + '_eqBtn">Show equations</button> ' +
      '<button type="button" class="vcBtn vcEqBtn" id="' + P + '_reset">Reset</button> ' +
      '<button type="button" class="vcBtn vcEqBtn" id="' + P + '_note">Create draft note</button></div>' +
      '<div class="vcNoteMsg vcHidden" id="' + P + '_noteMsg"></div>' +
      '<div class="vcEq vcHidden" id="' + P + '_eqBox">' + eqInner + '</div>' +
      '<div class="vcNotePreview vcHidden" id="' + P + '_notePreview"></div>';
  }

  function noteMsg(P, text, isErr) {
    $('#' + P + '_noteMsg').text(text || '').toggleClass('vcHidden', !text).toggleClass('vcNoteErr', !!isErr);
  }

  function createNote(tab, P) {
    var data, body, opts, r, err, $btn = $('#' + P + '_note');
    $('#' + P + '_notePreview').addClass('vcHidden').html('');
    data = tab.noteData();
    if (data.error) {
      noteMsg(P, data.error, true);
      return;
    }
    data = { blocks: noteBlocks(data) };
    body = window.PhaVancNote.buildBody(data);

    if (!window.PhaVancNote.inPowerChart()) {
      noteMsg(P, 'Not running in PowerChart: preview only, nothing was saved.', false);
      $('#' + P + '_notePreview').html('<div class="vcSubTitle vcFirst">Note preview</div>' + body).removeClass('vcHidden');
      return;
    }
    opts = { personId: toNum(ctxStr('personId')), encntrId: toNum(ctxStr('encntrId')), program: ctxStr('noteProgram') };
    if (!opts.personId || !opts.encntrId) {
      noteMsg(P, 'No patient or encounter in context; the note cannot be saved.', true);
      return;
    }
    if (lastNoteEventId) {
      if (!window.confirm('A draft note was already created from this calculator. Create another draft?')) return;
    } else if (!window.confirm('Save an in-progress Vancomycin Note (Pharmacy Progress Note) with these values and open it?')) {
      return;
    }
    $btn.prop('disabled', true);
    noteMsg(P, 'Saving draft note...', false);
    r = window.PhaVancNote.save(opts, window.PhaVancNote.buildRtf(data), 'SAVE');
    $btn.prop('disabled', false);
    if (r.status !== 'S' || !r.eventId) {
      noteMsg(P, 'The draft note was not saved. ' + (r.message || '') +
        (r.srvMissing ? ' Rejected fields: ' + r.srvMissing : ''), true);
      return;
    }
    lastNoteEventId = r.eventId;
    opts.windowTitle = 'Vancomycin Note';
    err = window.PhaVancNote.openNote(opts, r.eventId);
    if (err.error) {
      noteMsg(P, 'Draft note saved (event ' + r.eventId + '), but ' + (err.dynDocError ? err.dynDocError + ' ' : '') + err.error +
        ' Open Documentation, select the in-progress Vancomycin Note, and choose Modify.', true);
    } else {
      noteMsg(P, 'Draft note saved (event ' + r.eventId + ', program ' + r.program + ') and opened in ' +
        (err.how === 'DYNDOC' ? 'Dynamic Documentation' : 'Clinical Notes' + (err.dynDocError ? ' (' + err.dynDocError + ')' : '')) +
        '. If it closes before signing, find it in Documentation as an in-progress note.' +
        (r.srvMissing ? ' Rejected fields: ' + r.srvMissing : ''), false);
    }
  }

  /* ---------- Initial Dose tab ---------- */

  var EQ_INITIAL =
    '<div class="vcEqHead">Equations used on this tab</div><ul>' +
    '<li>IBW (Devine): male 50 + 2.3 &times; (height in &minus; 60); female 45.5 + 2.3 &times; (height in &minus; 60); height in = cm / 2.54.</li>' +
    '<li>AdjBW = IBW + 0.4 &times; (TBW &minus; IBW). BMI = TBW / (height in m)<sup>2</sup>.</li>' +
    '<li>Cockcroft-Gault CrCl (mL/min) = (140 &minus; age) &times; weight &times; (0.85 if female) / (72 &times; SCr), calculated with IBW, AdjBW and TBW.</li>' +
    '<li>CrCl weight selection: AdjBW if TBW &gt; 120% of IBW; TBW if TBW &lt; IBW; otherwise IBW.</li>' +
    '<li>Vd by BMI band: 0.7 L/kg &times; TBW if BMI &lt; 30; 0.6 L/kg if BMI 30-39.9; 0.5 L/kg if BMI &ge; 40.</li>' +
    '<li>Critically ill: consider Vd 0.9 L/kg &times; TBW; enter it in Manual Vd to use it.</li>' +
    '<li>Matzke Ke: Ke = 0.00083 &times; CrCl + 0.0044 (h<sup>-1</sup>).</li>' +
    '<li>CrCl/Vd option: CL = CrCl &times; 0.06 (L/h, CrCl in mL/min); Ke = CL / Vd.</li>' +
    '<li>Crass obese CL: CL = 9.656 &minus; 0.078 &times; age &minus; 2.009 &times; SCr + 1.09 &times; sex + 0.04 &times; TBW<sup>0.75</sup> (sex 1 = male, 0 = female); used with Matzke when TBW &gt; 120% of IBW. Otherwise CL = Ke &times; Vd.</li>' +
    '<li>Half-life: t&frac12; = 0.693 / Ke.</li>' +
    '<li>Suggested loading dose: 25-35 mg/kg TBW (20-25 mg/kg if BMI &ge; 30), rounded to the nearest 250 mg.</li>' +
    '<li>TDD = CL &times; target AUC24. Suggested MD = TDD &times; &tau; / 24, rounded to the nearest 250 mg.</li>' +
    '<li>Steady-state peak: Cmax = Dose &times; (1 &minus; e<sup>&minus;Ke&times;tinf</sup>) / (tinf &times; Vd &times; Ke &times; (1 &minus; e<sup>&minus;Ke&times;&tau;</sup>)).</li>' +
    '<li>Steady-state trough: Cmin = Cmax &times; e<sup>&minus;Ke&times;(&tau; &minus; tinf)</sup>.</li>' +
    '<li>AUC24: AUC<sub>inf</sub> = tinf &times; (Cmax + Cmin) / 2 (linear up); AUC<sub>elim</sub> = (Cmax &minus; Cmin) &times; (&tau; &minus; tinf) / ln(Cmax / Cmin) (log down); AUC24 = (AUC<sub>inf</sub> + AUC<sub>elim</sub>) &times; 24 / &tau;.</li>' +
    '</ul>';

  function createInitialTab(idx) {
    var P = 'vcI';
    var NUMS = ['age', 'height', 'tbw', 'scr', 'targetAuc', 'manualCrcl', 'manualVd', 'md', 'tau', 'tinf', 'ldDose', 'ldTinf'];
    var SELS = ['sex', 'keEq'];
    var EMPTY_CHECK = ['age', 'height', 'tbw', 'scr', 'manualCrcl', 'manualVd', 'md', 'tau', 'tinf', 'ldDose', 'sex'];
    var CH = { wrap: P + '_chartWrap', msg: P + '_chartMsg', legend: P + '_legend', plot: P + '_plot' };
    var state = { chart: null, chartMsg: '', lastSig: null };
    var tab = { broken: false };

    function id(n) {
      return P + '_' + n;
    }

    function shown() {
      return $('#vcPanel_' + idx).is(':visible');
    }

    tab.html = function () {
      var left, right, rec, regimen, pred;
      left =
        fRow(id('age'), 'Age (years)', tIn(id('age'))) +
        fRow(id('height'), 'Height (cm)', tIn(id('height'))) +
        fRow(id('tbw'), 'Total body weight (kg)', tIn(id('tbw'))) +
        fRow(id('sex'), 'Sex', sel(id('sex'), [['', 'Select'], ['1', 'Male (1)'], ['0', 'Female (0)']])) +
        fRow(id('scr'), 'SCr (mg/dL)', tIn(id('scr')), 'Not rounded up to 1 in elderly patients (clinical consideration)') +
        fRow(id('targetAuc'), 'Target AUC24 (mg&middot;h/L)', tIn(id('targetAuc')), 'Goal 400-600, typically 500') +
        fRow(id('keEq'), 'Ke equation', sel(id('keEq'), [['matzke', 'Matzke: Ke = 0.00083 x CrCl + 0.0044'], ['crclvd', 'CrCl/Vd: CL = CrCl x 0.06']])) +
        fRow(id('manualCrcl'), 'Manual CrCl (mL/min, optional)', tIn(id('manualCrcl')), 'Replaces the calculated CrCl') +
        fRow(id('manualVd'), 'Manual Vd (L, optional)', tIn(id('manualVd')), 'Replaces the calculated Vd. Critically ill: consider 0.9 L/kg x TBW') +
        (chartOn ? sourceNotesHtml() + scrTableHtml() : '');

      right =
        '<table class="vcTable">' +
        vRow('IBW (kg)', id('ibw')) + vRow('AdjBW (kg)', id('adjbw')) + vRow('BMI (kg/m<sup>2</sup>)', id('bmi')) +
        '</table>' +
        '<table class="vcTable"><tr><th colspan="2">CrCl by weight (mL/min)</th></tr>' +
        vRow('CrCl (IBW)', id('crclIbw'), undefined, id('rowIbw')) +
        vRow('CrCl (AdjBW)', id('crclAdjbw'), undefined, id('rowAdj')) +
        vRow('CrCl (TBW)', id('crclTbw'), undefined, id('rowTbw')) +
        '</table>' +
        '<div class="vcNote">Uses AdjBW if TBW &gt; 120% IBW, TBW if TBW &lt; IBW, IBW otherwise. Does not cap CrCl.</div>' +
        '<table class="vcTable">' +
        '<tr><td>CrCl used (mL/min)<span class="vcSmall" id="' + id('crclBasis') + '"></span></td><td class="vcNum" id="' + id('crclUsed') + '">' + DASH + '</td></tr>' +
        vRow('Ke (h<sup>-1</sup>)', id('ke')) +
        vRow('Half-life (h)', id('halfLife')) +
        '<tr><td>Vd (L)<span class="vcSmall" id="' + id('vdBasis') + '"></span></td><td class="vcNum" id="' + id('vd') + '">' + DASH + '</td></tr>' +
        '<tr><td>CL (L/h)<span class="vcSmall" id="' + id('clBasis') + '"></span></td><td class="vcNum" id="' + id('cl') + '">' + DASH + '</td></tr>' +
        '</table>';

      rec =
        '<div class="vcBox"><div class="vcBoxLabel">Loading dose range (<span id="' + id('ldLabel') + '">' + DASH + '</span>)</div>' +
        '<div class="vcBoxVal"><span id="' + id('ldRange') + '">' + DASH + '</span> mg</div>' +
        '<div>Rounded: <b><span id="' + id('ldRounded') + '">' + DASH + '</span> mg</b></div>' +
        '<div class="vcNote">Round to nearest 250 mg. Max 2500 mg peripheral line, 3000 mg central line.</div></div>' +
        '<div class="vcBox"><div class="vcBoxLabel">Estimated total daily dose</div>' +
        '<div class="vcBoxVal"><span id="' + id('tdd') + '">' + DASH + '</span> mg/day</div></div>' +
        '<div class="vcBox"><div class="vcBoxLabel">Suggested maintenance dose for the entered interval</div>' +
        '<div class="vcBoxVal"><span id="' + id('suggMd') + '">' + DASH + '</span> mg</div>' +
        '<div class="vcNote">TDD x &tau; / 24, rounded to 250 mg</div></div>';

      regimen =
        '<div class="vcSubTitle vcFirst">Empiric regimen</div>' +
        fRow(id('md'), 'Maintenance dose (mg)', tIn(id('md'))) +
        fRow(id('tau'), 'Dosing interval &tau; (h)', tIn(id('tau')), '~1-2 x half-life') +
        fRow(id('tinf'), 'Infusion time (h)', tIn(id('tinf'))) +
        '<div class="vcSubTitle">Optional chart inputs</div>' +
        fRow(id('ldDose'), 'Loading dose (mg)', tIn(id('ldDose'))) +
        fRow(id('ldTinf'), 'Loading dose infusion time (h)', tIn(id('ldTinf')));

      pred =
        '<table class="vcTable">' +
        '<tr><td>AUC24 (mg&middot;h/L)<span class="vcSmall">' + AUC_NOTE + '</span></td><td class="vcNum" id="' + id('auc') + '">' + DASH + '</td></tr>' +
        vRow('Trough (mcg/mL)<span class="vcSmall">' + TROUGH_NOTE + '</span>', id('trough')) +
        vRow('Peak (mcg/mL)', id('peak')) +
        '</table>';

      return '<div class="vcMsgs" id="' + id('msgs') + '"></div>' +
        '<div class="vcCols vcClear"><div class="vcCol">' + sec('Patient parameters', left) + '</div><div class="vcCol">' + sec('Calculated PK parameters', right) + '</div></div>' +
        '<div class="vcCols vcClear"><div class="vcCol">' + sec('Recommended dose', rec) + '</div><div class="vcCol">' + sec('Empiric regimen', regimen) + '</div></div>' +
        sec('Predicted steady-state PK', pred) +
        sec('Predicted concentration-time curve',
          '<div class="vcChartMsg" id="' + CH.msg + '"></div>' +
          '<div id="' + CH.wrap + '"><div class="vcYCap">Concentration (mcg/mL)</div><div class="vcPlotBox"><div class="vcPlot" id="' + CH.plot + '"></div></div>' +
          '<div class="vcCaption">Hours from first dose</div><div class="vcLegend" id="' + CH.legend + '"></div></div>') +
        bottomBar(P, EQ_INITIAL);
    };

    function buildChart(c) {
      var v = c.vals, dur, nInt, tEnd, doses = [], start, k, pts, series, ymax, leg, hasLd;
      dur = 5 * v.halfLife;
      if (dur < 48) dur = 48;
      if (dur > 120) dur = 120;
      nInt = Math.ceil(dur / c.tau - 1e-9);
      tEnd = nInt * c.tau;
      hasLd = c.ld !== null && c.ld > 0;
      if (hasLd) {
        doses.push({ t: 0, amt: c.ld, tinf: c.ldInf });
        start = 1;
      } else {
        start = 0;
      }
      for (k = start; k < nInt; k++) {
        doses.push({ t: k * c.tau, amt: c.md, tinf: c.tinf });
        if (doses.length > 400) return { msg: 'Too many doses to chart; check the dosing interval.' };
      }
      pts = PhaVancPK.curve(doses, v.ke, v.vd, tEnd, 0.25);
      if (!pts.length) return { msg: 'The curve could not be computed from these inputs.' };
      series = [{ data: pts, color: C_CUR }];
      leg = swatch(C_CUR, 'Predicted concentration');
      if (isNum(v.peak)) {
        series.push(refLine(v.peak, tEnd, C_PEAK));
        leg += swatch(C_PEAK, 'Steady-state peak (' + fmt(v.peak, 1) + ' mcg/mL)');
      }
      if (isNum(v.trough)) {
        series.push(refLine(v.trough, tEnd, C_TROUGH));
        leg += swatch(C_TROUGH, 'Steady-state trough (' + fmt(v.trough, 1) + ' mcg/mL)');
      }
      series.push(refLine(10, tEnd, C_TARGET));
      leg += swatch(C_TARGET, '10 mcg/mL');
      ymax = seriesMax(pts, 10);
      if (isNum(v.peak) && v.peak > ymax) ymax = v.peak;
      return {
        series: series,
        xmax: tEnd,
        ymax: niceMax(ymax),
        tickSize: tEnd <= 60 ? 6 : 12,
        legendHtml: leg
      };
    }

    tab.plotNow = function () {
      var cfg;
      if (!shown()) return;
      try {
        if (!state.chart) {
          chartMessage(CH, state.chartMsg);
          return;
        }
        cfg = buildChart(state.chart);
        if (cfg.msg) chartMessage(CH, cfg.msg);
        else chartDraw(CH, cfg, false);
      } catch (e) {
        chartMessage(CH, 'The chart could not be drawn.');
      }
    };
    tab.schedulePlot = debounce(tab.plotNow, 150);
    tab.onShow = function () {
      tab.plotNow();
    };

    function render(f, res) {
      var v = res.values, basis = v.crclBasis, empty, m = {}, md, tau, tinf, ld, ldInf;
      empty = allBlank(f, EMPTY_CHECK);
      renderMsgs(id('msgs'), res, empty, '', false);

      m[id('ibw')] = fmt(v.ibw, 1);
      m[id('adjbw')] = fmt(v.adjbw, 1);
      m[id('bmi')] = fmt(v.bmi, 1);
      m[id('crclIbw')] = fmt(v.crclIbw, 1);
      m[id('crclAdjbw')] = fmt(v.crclAdjbw, 1);
      m[id('crclTbw')] = fmt(v.crclTbw, 1);
      m[id('crclUsed')] = fmt(v.crclUsed, 1);
      m[id('crclBasis')] = basis ? 'Basis: ' + esc(basis) : '';
      m[id('ke')] = fmt(v.ke, 4);
      m[id('halfLife')] = fmt(v.halfLife, 1);
      m[id('vd')] = fmt(v.vd, 1);
      m[id('vdBasis')] = v.vdBasis ? esc(v.vdBasis) : '';
      m[id('cl')] = fmt(v.cl, 2);
      m[id('clBasis')] = v.clBasis ? 'Basis: ' + esc(v.clBasis) : '';
      if (isNum(v.ldLow)) {
        m[id('ldLabel')] = v.ldObese ? 'obese, 20-25 mg/kg TBW' : '25-35 mg/kg TBW';
        m[id('ldRange')] = fmt(v.ldLow, 0) + ' &ndash; ' + fmt(v.ldHigh, 0);
        m[id('ldRounded')] = fmt(v.ldLowRounded, 0) + ' &ndash; ' + fmt(v.ldHighRounded, 0);
      } else {
        m[id('ldLabel')] = DASH;
        m[id('ldRange')] = DASH;
        m[id('ldRounded')] = DASH;
      }
      m[id('tdd')] = fmt(v.tdd, 0);
      m[id('suggMd')] = fmt(v.suggestedMd, 0);
      m[id('auc')] = aucBadge(v.auc24);
      m[id('trough')] = troughBadge(v.trough);
      m[id('peak')] = fmt(v.peak, 1);
      setHtml(m);

      $('#' + id('rowIbw')).toggleClass('vcHi', basis === 'IBW');
      $('#' + id('rowAdj')).toggleClass('vcHi', basis === 'AdjBW');
      $('#' + id('rowTbw')).toggleClass('vcHi', basis === 'TBW');

      md = toNum(f.md);
      tau = toNum(f.tau);
      tinf = toNum(f.tinf);
      ld = toNum(f.ldDose);
      ldInf = toNum(f.ldTinf);
      if (ldInf === null) ldInf = 2;
      state.chart = null;
      if (!isNum(v.ke) || !isNum(v.vd) || v.ke <= 0 || v.vd <= 0 || md === null || md <= 0 || tau === null || tau <= 0 || tinf === null || tinf <= 0) {
        state.chartMsg = 'Enter the patient parameters, maintenance dose, interval, and infusion time to draw the curve.';
      } else if (tinf >= tau) {
        state.chartMsg = 'Infusion time must be shorter than the dosing interval to draw the curve.';
      } else if (ld !== null && ld > 0 && ldInf <= 0) {
        state.chartMsg = 'Loading dose infusion time must be greater than 0 to draw the curve.';
      } else {
        state.chart = { vals: v, md: md, tau: tau, tinf: tinf, ld: ld, ldInf: ldInf };
      }
    }

    tab.update = function (force) {
      var f, res;
      try {
        f = readForm(P, NUMS, SELS, []);
        if (!force && f._sig === state.lastSig) return;
        state.lastSig = f._sig;
        res = PhaVancPK.initial({
          age: f.age, heightCm: f.height, tbw: f.tbw, sex: f.sex, scr: f.scr, targetAuc: f.targetAuc,
          keEq: f.keEq, manualCrcl: f.manualCrcl, manualVd: f.manualVd,
          md: f.md, tau: f.tau, tinf: f.tinf
        });
        state.f = f;
        state.res = res;
        render(f, res);
      } catch (e) {
        state.res = null;
        state.chart = null;
        state.chartMsg = 'Chart unavailable.';
        $('#' + id('msgs')).html('<ul class="vcErrors"><li>Calculation error: ' + esc(e && e.message) + '</li></ul>');
      }
      tab.schedulePlot();
    };

    tab.reset = function () {
      var i;
      for (i = 0; i < NUMS.length; i++) $('#' + id(NUMS[i])).val('');
      $('#' + id('targetAuc')).val('500');
      $('#' + id('ldDose')).val(pre.ldDose);
      $('#' + id('ldTinf')).val(pre.ldTinf || '2');
      $('#' + id('sex')).val(pre.sex);
      $('#' + id('keEq')).val('matzke');
      $('#' + id('age')).val(pre.age);
      $('#' + id('height')).val(pre.height);
      $('#' + id('tbw')).val(pre.weight);
      $('#' + id('scr')).val(pre.scr);
      $('#' + id('md')).val(pre.md);
      $('#' + id('tau')).val(pre.tau);
      $('#' + id('tinf')).val(pre.tinf);
      tab.update(true);
    };

    tab.noteData = function () {
      var f = state.f, v = state.res && state.res.values, ld;
      if (!f || !v || !isNum(v.auc24)) {
        return { error: 'Complete the patient parameters and the empiric regimen (dose, interval, infusion time) before creating a note.' };
      }
      /* Entered doses only; the calculator's suggested doses are left off the note. */
      if (trim(f.ldDose)) {
        ld = trim(f.ldDose) + ' mg, infused over ' + (trim(f.ldTinf) || '2') + ' h';
        if (pre.ldDose && toNum(f.ldDose) === toNum(pre.ldDose)) ld += ' (Once order)';
      }
      else ld = 'not entered';
      return {
        title: 'Vancomycin Pharmacokinetic Dosing - Initial Dose',
        targetAuc: f.targetAuc,
        sections: [
          { title: 'Patient parameters', rows: [
            ['Age', sv(f.age, 'years')], ['Sex', sexTxt(f.sex)], ['Height', sv(f.height, 'cm')],
            ['Total body weight', sv(f.tbw, 'kg')], ['IBW', nv(v.ibw, 1, 'kg')], ['AdjBW', nv(v.adjbw, 1, 'kg')],
            ['BMI', nv(v.bmi, 1, 'kg/m2')], ['SCr', sv(f.scr, 'mg/dL')],
            ['CrCl used', nv(v.crclUsed, 1, 'mL/min') + basisTxt(v.crclBasis)]] },
          { title: 'Estimated PK parameters', rows: [
            ['Vd', nv(v.vd, 1, 'L') + basisTxt(v.vdBasis)], ['Ke', nv(v.ke, 4, '1/h')],
            ['Half-life', nv(v.halfLife, 1, 'h')], ['CL', nv(v.cl, 2, 'L/h')]] },
          { title: 'Regimen', plain: true, rows: [
            ['Target AUC24', sv(f.targetAuc, 'mg*h/L')], ['Loading dose', ld],
            ['Maintenance dose', regimenTxt(f.md, f.tau, f.tinf)]] },
          { title: 'Predicted steady state', rows: [
            ['AUC24', nv(v.auc24, 0, 'mg*h/L')], ['Peak', nv(v.peak, 1, 'mcg/mL')], ['Trough', nv(v.trough, 1, 'mcg/mL')]] }
        ]
      };
    };

    tab.wire = function () {
      $('#vcPanel_' + idx).bind('input keyup change', function (ev) {
        var t = ev.target;
        if (t && (t.tagName === 'INPUT' || t.tagName === 'SELECT')) tab.update(false);
      });
      $('#' + id('reset')).bind('click', function () {
        tab.reset();
      });
      $('#' + id('note')).bind('click', function () {
        createNote(tab, P);
      });
      bindTip($('#' + CH.plot), false);
      wireEquationToggle(id('eqBtn'), id('eqBox'));
    };

    return tab;
  }

  /* ---------- Revision Dose tab ---------- */

  var EQ_REVISION =
    '<div class="vcEqHead">Equations used on this tab</div><ul>' +
    '<li>Ke from two levels <span class="vcEqCell">(Revision Dose!F5)</span>: Ke = ln(measured peak / measured trough) / hours between the levels; hours between = (dose-to-trough hours) &minus; (dose-to-peak hours).</li>' +
    '<li>Half-life: t&frac12; = 0.693 / Ke.</li>' +
    '<li>Back-extrapolated true peak = measured peak / e<sup>&minus;Ke&times;t</sup>, where t = hours from end of infusion to the peak draw.</li>' +
    '<li>True trough = true peak &times; e<sup>&minus;Ke&times;(&tau; &minus; tinf)</sup>.</li>' +
    '<li>Sawchuk-Zaske Vd <span class="vcEqCell">(Revision Dose!F7)</span>: Vd = Dose &times; (1 &minus; e<sup>&minus;Ke&times;tinf</sup>) / (tinf &times; Ke &times; (true peak &minus; true trough &times; e<sup>&minus;Ke&times;tinf</sup>)), with Dose = TDD / 24 &times; &tau;.</li>' +
    '<li>CL = Vd &times; Ke.</li>' +
    '<li>AUC24 <span class="vcEqCell">(Calculations!B2, B13)</span>: AUC<sub>inf</sub> = tinf &times; (true peak + true trough) / 2; AUC<sub>elim</sub> = (true peak &minus; true trough) / Ke; AUC24 = (AUC<sub>inf</sub> + AUC<sub>elim</sub>) &times; 24 / &tau;.</li>' +
    '<li>New TDD = TDD &times; target AUC24 / current AUC24. Suggested MD = TDD &times; &tau; / 24, rounded to the nearest 250 mg.</li>' +
    '<li>Predicted new peak <span class="vcEqCell">(Revision Dose!C28)</span>: Cmax = MD &times; (1 &minus; e<sup>&minus;Ke&times;tinf</sup>) / (CL &times; tinf &times; (1 &minus; e<sup>&minus;Ke&times;&tau;</sup>)); trough = Cmax &times; e<sup>&minus;Ke&times;(&tau; &minus; tinf)</sup>.</li>' +
    '<li>New AUC24 <span class="vcEqCell">(Calculations!B6-B7)</span>: same trapezoid/elimination form as above, using the predicted new peak and trough.</li>' +
    '<li>Chart: steady-state curves from the patient-specific Ke and Vd.</li>' +
    '</ul>';

  function createRevisionTab(idx) {
    var P = 'vcR';
    var NUMS = ['targetAuc', 'tbw', 'peak', 'trough', 'tdd', 'tau', 'tinf', 'newMd', 'newTau', 'newTinf'];
    var DTS = ['troughDt', 'peakDt', 'doseBetweenDt', 'doseBeforeTroughDt'];
    var EMPTY_CHECK = ['tbw', 'peak', 'trough', 'tdd', 'tau', 'tinf', 'newMd', 'newTau', 'newTinf', 'troughDt', 'peakDt', 'doseBetweenDt', 'doseBeforeTroughDt'];
    var CH = { wrap: P + '_chartWrap', msg: P + '_chartMsg', legend: P + '_legend', plot: P + '_plot' };
    var state = { chart: null, chartMsg: '', lastSig: null };
    var tab = { broken: false };

    function id(n) {
      return P + '_' + n;
    }

    function shown() {
      return $('#vcPanel_' + idx).is(':visible');
    }

    tab.html = function () {
      var inputs, calc, rec, newReg, pred, chartData;
      inputs =
        fRow(id('targetAuc'), 'Target AUC24 (mg&middot;h/L)', tIn(id('targetAuc')), 'Goal 400-600, typically 500') +
        fRow(id('tbw'), 'Total body weight (kg)', tIn(id('tbw'))) +
        fRow(id('peak'), 'Measured peak (mcg/mL)', tIn(id('peak'))) +
        fRow(id('trough'), 'Measured trough (mcg/mL)', tIn(id('trough'))) +
        fRow(id('tdd'), 'Current total daily dose (mg/day)', tIn(id('tdd'))) +
        fRow(id('tau'), 'Dosing interval &tau; (h)', tIn(id('tau'))) +
        fRow(id('tinf'), 'Infusion time (h)', tIn(id('tinf'))) +
        fRow(id('troughDt'), 'Trough date/time', tIn(id('troughDt'), DT_HINT, 'vcDt')) +
        fRow(id('peakDt'), 'Peak date/time', tIn(id('peakDt'), DT_HINT, 'vcDt')) +
        fRow(id('doseBetweenDt'), 'Dose between peak and trough', tIn(id('doseBetweenDt'), DT_HINT, 'vcDt'), 'Start time of the dose given before the peak') +
        fRow(id('doseBeforeTroughDt'), 'Dose before trough', tIn(id('doseBeforeTroughDt'), DT_HINT, 'vcDt'), 'Start time of the dose given before the trough');

      calc =
        '<table class="vcTable">' +
        vRow('Ke (h<sup>-1</sup>)', id('ke')) +
        vRow('Half-life (h)', id('halfLife')) +
        vRow('Vd (L)', id('vd')) +
        vRow('CL (L/h)', id('cl')) +
        '<tr><td>Calculated AUC24 (mg&middot;h/L)</td><td class="vcNum" id="' + id('auc') + '">' + DASH + '</td></tr>' +
        '</table>' +
        '<table class="vcTable"><tr><th colspan="2">Timing and back-extrapolation</th></tr>' +
        vRow('End of infusion time', id('endInf')) +
        vRow('End of infusion to measured peak (h)', id('hrsEndToPeak')) +
        vRow('Start of dose to measured peak (h)', id('hrsDoseToPeak')) +
        vRow('Start of dose to measured trough (h)', id('hrsDoseToTrough')) +
        '<tr><td>Hours between levels (used for Ke)<span class="vcFieldErr" id="' + id('hrsBetween') + '_e"></span></td><td class="vcNum" id="' + id('hrsBetween') + '">' + DASH + '</td></tr>' +
        vRow('Predicted true peak (mcg/mL)', id('truePeak')) +
        vRow('Predicted true trough (mcg/mL)', id('trueTrough')) +
        '</table>';

      rec =
        '<div class="vcBox"><div class="vcBoxLabel">New estimated total daily dose</div>' +
        '<div class="vcBoxVal"><span id="' + id('newTdd') + '">' + DASH + '</span> mg/day</div></div>' +
        '<div class="vcBox"><div class="vcBoxLabel">Suggested new maintenance dose</div>' +
        '<div class="vcBoxVal"><span id="' + id('suggMd') + '">' + DASH + '</span> mg</div>' +
        '<div class="vcNote">MD = TDD x &tau; / 24, round to nearest 250 mg</div></div>';

      newReg =
        fRow(id('newMd'), 'Maintenance dose (mg)', tIn(id('newMd'))) +
        fRow(id('newTau'), 'Dosing interval (h)', tIn(id('newTau'))) +
        fRow(id('newTinf'), 'Infusion time (h)', tIn(id('newTinf')));

      pred =
        '<table class="vcTable">' +
        '<tr><td>AUC24 (mg&middot;h/L)<span class="vcSmall">' + AUC_NOTE + '</span></td><td class="vcNum" id="' + id('newAuc') + '">' + DASH + '</td></tr>' +
        vRow('Trough (mcg/mL)', id('newTrough')) +
        vRow('Peak (mcg/mL)<span class="vcSmall">' + TROUGH_NOTE + '</span>', id('newPeak')) +
        '</table>';

      chartData = chartOn ?
        sec('Chart data (last 5 days)',
          '<div class="vcNote" id="' + id('pickMsg') + '">' + PICK_HINT + '</div>' +
          (model.levels.length ? '<div class="vcSubTitle vcFirst">Vancomycin levels</div>' + levelsTableHtml(P) : '') +
          (model.admins.length ? '<div class="vcSubTitle">Vancomycin administrations</div>' + adminsTableHtml(P) : '')) : '';

      return '<div class="vcMsgs" id="' + id('msgs') + '"></div>' +
        (chartOn ? orderSummaryHtml() + pairNotesHtml() : '') +
        '<div class="vcCols vcClear"><div class="vcCol">' + sec('Measured levels and current regimen', inputs) + '</div><div class="vcCol">' + sec('Calculated patient-specific PK', calc) + '</div></div>' +
        chartData +
        '<div class="vcCols vcClear"><div class="vcCol">' + sec('Recommended dose', rec) + sec('New regimen', newReg) + '</div><div class="vcCol">' + sec('Predicted PK for the new regimen', pred) + '</div></div>' +
        sec('Concentration-time curves at steady state',
          '<div class="vcChartMsg" id="' + CH.msg + '"></div>' +
          '<div id="' + CH.wrap + '"><div class="vcYCap">Concentration (mcg/mL)</div><div class="vcPlotBox"><div class="vcPlot" id="' + CH.plot + '"></div></div>' +
          '<div class="vcCaption">Hours after dose start</div><div class="vcLegend" id="' + CH.legend + '"></div></div>') +
        bottomBar(P, EQ_REVISION);
    };

    function buildChart(c) {
      var v = c.rev, f = c.f, tdd = toNum(f.tdd), tau = toNum(f.tau), tinf = toNum(f.tinf);
      var newMd = toNum(f.newMd), newTau = toNum(f.newTau), newTinf = toNum(f.newTinf);
      var peak = toNum(f.peak), trough = toNum(f.trough);
      var longest, xmax, nCur, nNew, cur, nw, series, ymax, leg, maxX, hasNew;
      if (tdd === null || tau === null || tinf === null || tau <= 0 || tinf <= 0 || tinf >= tau) {
        return { msg: 'Enter a valid current regimen (total daily dose, interval, infusion time) to draw the curves.' };
      }
      longest = tau;
      if (newTau !== null && newTau > longest) longest = newTau;
      xmax = 2 * longest;
      maxX = xmax;
      if (isNum(v.hrsDoseToPeak) && v.hrsDoseToPeak > maxX) maxX = v.hrsDoseToPeak;
      if (isNum(v.hrsDoseToTrough) && v.hrsDoseToTrough > maxX) maxX = v.hrsDoseToTrough;
      xmax = Math.ceil(maxX);
      nCur = Math.ceil(xmax / tau - 1e-9);
      if (nCur > 200) return { msg: 'Too many dosing intervals to chart; check the dosing interval.' };
      cur = PhaVancPK.ssCurve(tdd * tau / 24, tau, tinf, v.ke, v.vd, nCur, 0.1);
      if (!cur.length) return { msg: 'The curves could not be computed from these inputs.' };
      series = [{ data: cur, color: C_CUR }];
      leg = swatch(C_CUR, 'Current regimen');
      ymax = seriesMax(cur, 10);
      hasNew = false;
      if (isNum(v.newPeak) && newMd !== null && newTau !== null && newTinf !== null && newTau > 0) {
        nNew = Math.ceil(xmax / newTau - 1e-9);
        if (nNew <= 200) {
          nw = PhaVancPK.ssCurve(newMd, newTau, newTinf, v.ke, v.vd, nNew, 0.1);
          if (nw.length) {
            series.push({ data: nw, color: C_NEW });
            hasNew = true;
            ymax = seriesMax(nw, ymax);
          }
        }
      }
      if (hasNew) leg += swatch(C_NEW, 'New regimen');
      if (isNum(v.hrsDoseToPeak) && peak !== null) {
        series.push({ data: [[v.hrsDoseToPeak, peak]], color: C_PEAK, lines: { show: false }, points: { show: true, radius: 4, fill: true, fillColor: C_PEAK } });
        leg += swatch(C_PEAK, 'Measured peak (' + fmt(peak, 1) + ' mcg/mL)');
        if (peak > ymax) ymax = peak;
      }
      if (isNum(v.hrsDoseToTrough) && trough !== null) {
        series.push({ data: [[v.hrsDoseToTrough, trough]], color: C_TROUGH, lines: { show: false }, points: { show: true, radius: 4, fill: true, fillColor: C_TROUGH } });
        leg += swatch(C_TROUGH, 'Measured trough (' + fmt(trough, 1) + ' mcg/mL)');
        if (trough > ymax) ymax = trough;
      }
      series.push(refLine(10, xmax, C_TARGET));
      leg += swatch(C_TARGET, '10 mcg/mL');
      return { series: series, xmax: xmax, ymax: niceMax(ymax), tickSize: null, legendHtml: leg };
    }

    tab.plotNow = function () {
      var cfg;
      if (!shown()) return;
      try {
        if (!state.chart) {
          chartMessage(CH, state.chartMsg);
          return;
        }
        cfg = buildChart(state.chart);
        if (cfg.msg) chartMessage(CH, cfg.msg);
        else chartDraw(CH, cfg, false);
      } catch (e) {
        chartMessage(CH, 'The chart could not be drawn.');
      }
    };
    tab.schedulePlot = debounce(tab.plotNow, 150);
    tab.onShow = function () {
      tab.plotNow();
    };

    function markUsed(f) {
      var i, l, a, used, pk = toNum(f.peak), tr = toNum(f.trough);
      for (i = 0; i < model.levels.length; i++) {
        l = model.levels[i];
        used = '';
        if (isNum(l.value) && sameDt(l.dt, f.peakDt) && pk === l.value) used = 'Peak';
        else if (isNum(l.value) && sameDt(l.dt, f.troughDt) && tr === l.value) used = 'Trough';
        $('#' + id('lvUsed_' + i)).text(used);
        $('#' + id('lv_' + i)).toggleClass('vcHi', used !== '');
      }
      for (i = 0; i < model.admins.length; i++) {
        a = model.admins[i];
        used = '';
        if (a.isIv && sameDt(a.start, f.doseBetweenDt)) used = 'Dose before peak';
        if (a.isIv && sameDt(a.start, f.doseBeforeTroughDt)) used += (used ? ' / ' : '') + 'Dose before trough';
        $('#' + id('adUsed_' + i)).text(used);
        $('#' + id('ad_' + i)).toggleClass('vcHi', used !== '');
      }
    }

    tab.pick = function (act, n) {
      var l, a, doseId, msg = '';
      if (act === 'peak' || act === 'trough') {
        l = model.levels[n];
        if (!l || !isNum(l.value)) return;
        doseId = id(act === 'peak' ? 'doseBetweenDt' : 'doseBeforeTroughDt');
        a = window.PhaVancChart.lastAdminBefore(model.admins, l.dt);
        $('#' + id(act)).val(roundStr(l.value, 3));
        $('#' + id(act + 'Dt')).val(dtText(l.dt, ''));
        $('#' + doseId).val(a ? dtText(a.start, a.startStr) : '');
        if (!l.dt) msg = 'This level has no collection time; enter the date/time.';
        else if (!a) msg = 'No IV vancomycin administration was found before this level; enter the dose time.';
      } else if (act === 'dosePeak' || act === 'doseTrough') {
        a = model.admins[n];
        if (!a || !a.isIv || !isDateObj(a.start)) return;
        $('#' + id(act === 'dosePeak' ? 'doseBetweenDt' : 'doseBeforeTroughDt')).val(dtText(a.start, a.startStr));
      } else {
        return;
      }
      $('#' + id('pickMsg')).text(msg || PICK_HINT);
      tab.update(true);
    };

    function render(f, res) {
      var v = res.values, m = {}, empty;
      empty = allBlank(f, EMPTY_CHECK);
      renderMsgs(id('msgs'), res, empty, 'Enter the measured levels, current regimen and the four date/times to calculate.');

      m[id('ke')] = fmt(v.ke, 4);
      m[id('halfLife')] = fmt(v.halfLife, 1);
      m[id('vd')] = fmt(v.vd, 1);
      m[id('cl')] = fmt(v.cl, 2);
      m[id('auc')] = aucBadge(v.auc24);
      m[id('endInf')] = fmtDt(v.endOfInfusion);
      m[id('hrsEndToPeak')] = fmt(v.hrsEndInfusionToPeak, 2);
      m[id('hrsDoseToPeak')] = fmt(v.hrsDoseToPeak, 2);
      m[id('hrsDoseToTrough')] = fmt(v.hrsDoseToTrough, 2);
      m[id('hrsBetween')] = fmt(v.hrsPeakToTroughForKe, 2);
      m[id('truePeak')] = fmt(v.truePeak, 1);
      m[id('trueTrough')] = troughBadge(v.trueTrough);
      m[id('newTdd')] = fmt(v.newTdd, 0);
      m[id('suggMd')] = fmt(v.suggestedNewMd, 0);
      m[id('newAuc')] = aucBadge(v.newAuc24);
      m[id('newTrough')] = troughBadge(v.newTrough);
      m[id('newPeak')] = fmt(v.newPeak, 1);
      setHtml(m);
      if (chartOn) markUsed(f);

      if (isNum(v.ke) && isNum(v.vd) && v.ke > 0 && v.vd > 0) {
        state.chart = { rev: v, f: f };
      } else {
        state.chart = null;
        state.chartMsg = 'Enter the measured levels and current regimen to draw the curves.';
      }
    }

    tab.update = function (force) {
      var f, res;
      try {
        f = readForm(P, NUMS, [], DTS);
        if (!force && f._sig === state.lastSig) return;
        state.lastSig = f._sig;
        res = PhaVancPK.revision({
          targetAuc: f.targetAuc, tbw: f.tbw, peak: f.peak, trough: f.trough, tdd: f.tdd, tau: f.tau, tinf: f.tinf,
          troughDt: f.troughDt, peakDt: f.peakDt, doseBetweenDt: f.doseBetweenDt, doseBeforeTroughDt: f.doseBeforeTroughDt,
          newMd: f.newMd, newTau: f.newTau, newTinf: f.newTinf
        });
        state.f = f;
        state.res = res;
        render(f, res);
      } catch (e) {
        state.res = null;
        state.chart = null;
        state.chartMsg = 'Chart unavailable.';
        $('#' + id('msgs')).html('<ul class="vcErrors"><li>Calculation error: ' + esc(e && e.message) + '</li></ul>');
      }
      tab.schedulePlot();
    };

    tab.reset = function () {
      var i;
      for (i = 0; i < NUMS.length; i++) $('#' + id(NUMS[i])).val('');
      for (i = 0; i < DTS.length; i++) $('#' + id(DTS[i])).val('');
      $('#' + id('targetAuc')).val('500');
      $('#' + id('tbw')).val(pre.weight);
      $('#' + id('tdd')).val(pre.tdd);
      $('#' + id('tau')).val(pre.tau);
      $('#' + id('tinf')).val(pre.tinf);
      $('#' + id('newTau')).val(pre.tau);
      $('#' + id('newTinf')).val(pre.tinf);
      $('#' + id('peak')).val(pre.peak);
      $('#' + id('peakDt')).val(pre.peakDt);
      $('#' + id('trough')).val(pre.trough);
      $('#' + id('troughDt')).val(pre.troughDt);
      $('#' + id('doseBetweenDt')).val(pre.doseBetweenDt);
      $('#' + id('doseBeforeTroughDt')).val(pre.doseBeforeTroughDt);
      $('#' + id('pickMsg')).text(PICK_HINT);
      tab.update(true);
    };

    tab.noteData = function () {
      var f = state.f, v = state.res && state.res.values;
      if (!f || !v || !isNum(v.auc24)) {
        return { error: 'Complete the measured levels, current regimen and the four date/times before creating a note.' };
      }
      return {
        title: 'Vancomycin Pharmacokinetic Dosing - Revision (2 levels)',
        targetAuc: f.targetAuc,
        sections: [
          { title: 'Measured levels', rows: [
            ['Peak', sv(f.peak, 'mcg/mL') + ', drawn ' + dv(f.peakDt)],
            ['Trough', sv(f.trough, 'mcg/mL') + ', drawn ' + dv(f.troughDt)],
            ['Dose before peak started', dv(f.doseBetweenDt)],
            ['Dose before trough started', dv(f.doseBeforeTroughDt)]] },
          { title: 'Current regimen', plain: true, rows: [
            ['Total daily dose', sv(f.tdd, 'mg/day')], ['Dosing interval', sv(f.tau, 'h')], ['Infusion time', sv(f.tinf, 'h')],
            ['Total body weight', sv(f.tbw, 'kg')]] },
          { title: 'Patient-specific PK', rows: [
            ['Ke', nv(v.ke, 4, '1/h')], ['Half-life', nv(v.halfLife, 1, 'h')], ['Vd', nv(v.vd, 1, 'L')], ['CL', nv(v.cl, 2, 'L/h')],
            ['True peak', nv(v.truePeak, 1, 'mcg/mL')], ['True trough', nv(v.trueTrough, 1, 'mcg/mL')],
            ['Current AUC24', nv(v.auc24, 0, 'mg*h/L')]] },
          { title: 'New regimen', plain: true, rows: [
            ['Target AUC24', sv(f.targetAuc, 'mg*h/L')],
            ['New regimen', regimenTxt(f.newMd, f.newTau, f.newTinf)]] },
          { title: 'Predicted with new regimen', rows: [
            ['Predicted AUC24', nv(v.newAuc24, 0, 'mg*h/L')], ['Predicted peak', nv(v.newPeak, 1, 'mcg/mL')],
            ['Predicted trough', nv(v.newTrough, 1, 'mcg/mL')]] }
        ]
      };
    };

    tab.wire = function () {
      $('#vcPanel_' + idx).bind('input keyup change', function (ev) {
        var t = ev.target;
        if (t && t.tagName === 'INPUT') tab.update(false);
      });
      $('#vcPanel_' + idx).bind('click', function (ev) {
        var $b = $(ev.target).closest('button.vcPick');
        if ($b.length && !$b.prop('disabled')) tab.pick($b.attr('data-act'), parseInt($b.attr('data-idx'), 10));
      });
      $('#' + id('reset')).bind('click', function () {
        tab.reset();
      });
      $('#' + id('note')).bind('click', function () {
        createNote(tab, P);
      });
      bindTip($('#' + CH.plot), true);
      wireEquationToggle(id('eqBtn'), id('eqBox'));
    };

    return tab;
  }

  /* ---------- shell and tabs ---------- */

  function showTab(i) {
    var j;
    for (j = 0; j < tabs.length; j++) {
      $('#vcPanel_' + j).toggleClass('vcHidden', j !== i);
      $('#vcTabBtn_' + j).toggleClass('vcTabOn', j === i);
    }
    activeIdx = i;
    // Flot needs a visible, sized placeholder, so each chart is re-plotted after its panel is displayed.
    if (tabs[i] && !tabs[i].broken) {
      try {
        tabs[i].onShow();
      } catch (e) {
        tabs[i].broken = true;
      }
    }
  }

  function buildShell() {
    var name = ctxStr('patientName'), fin = ctxStr('fin'), status = ctxStr('statusMsg'), h;
    h = '<div class="vcHeader">Vancomycin AUC Calculator</div>';
    if (name) {
      h += '<div class="vcPatient"><span class="vcPtName">' + esc(name) + '</span>' +
        (fin ? ' &nbsp;&middot;&nbsp; FIN: ' + esc(fin) : '') + '</div>';
    } else {
      h += '<div class="vcPatient">Local test - no patient context</div>';
    }
    if (status) h += '<div class="vcNotice">' + esc(status) + '</div>';
    h += '<div class="vcTabs vcClear">' +
      '<button type="button" class="vcTab vcTabOn" id="vcTabBtn_0" data-idx="0">Initial Dose</button>' +
      '<button type="button" class="vcTab" id="vcTabBtn_1" data-idx="1">Revision Dose (2 levels)</button></div>';
    h += '<div class="vcPanel" id="vcPanel_0"></div><div class="vcPanel vcHidden" id="vcPanel_1"></div>';
    return h;
  }

  function loadFailed(msg) {
    var el = document.getElementById('vancApp');
    if (el) el.innerHTML = '<div style="padding:12px;color:red;font-family:Arial">' + esc(msg) + '</div>';
  }

  function doInit(context) {
    var i, t, $panel;
    if (!window.jQuery || !window.PhaVancPK || !window.PhaVancChart || !window.PhaVancNote) {
      loadFailed('The calculator scripts did not load completely (jQuery, PhaVancPK, PhaVancChart or PhaVancNote missing).');
      return;
    }
    $ = window.jQuery;
    if (!$('#vancApp').length) return;
    ctx = unwrapCtx(context);
    model = window.PhaVancChart.normalize(context);
    pair = window.PhaVancChart.autoPair(model);
    reg = window.PhaVancChart.regimen(model);
    chartOn = hasChartData();
    pre = buildPre();
    $('#vancApp').html(buildShell());
    if (tipEl) $(tipEl).remove();
    tipEl = $('<div class="vcTip"></div>').appendTo('body')[0];

    tabs = [createInitialTab(0), createRevisionTab(1)];
    for (i = 0; i < tabs.length; i++) {
      t = tabs[i];
      $panel = $('#vcPanel_' + i);
      try {
        $panel.html(t.html());
        t.wire();
        t.reset();
      } catch (e) {
        t.broken = true;
        $panel.html('<div class="vcErrors" style="padding:6px 10px">This tab could not be built: ' + esc(e && e.message) + '</div>');
      }
    }
    $('#vancApp').bind('click', function (ev) {
      var $b = $(ev.target).closest('.vcTab');
      if ($b.length) showTab(parseInt($b.attr('data-idx'), 10));
    });
    showTab(0);
  }

  return {
    init: function (context) {
      try {
        doInit(context);
      } catch (e) {
        loadFailed('The calculator failed to start: ' + (e && e.message ? e.message : 'unknown error'));
      }
    }
  };
})();

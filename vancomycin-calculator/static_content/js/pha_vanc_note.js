/* Vancomycin draft note: builds the note as RTF, saves it as an in-progress standard clinical
   note (Pharmacy Progress Note) through pha_vanc_note_save (XMLCclRequest). buildBody makes
   the same content as HTML for the browser preview.
   ES5 / IE10 document mode. Source is pure ASCII. No jQuery, so node tests can load it. */
(function () {
  'use strict';

  var DEFAULT_PROGRAM = 'PHA_VANC_NOTE_SAVE';
  var MAX_BODY = 20000;

  function str(x) {
    return x === null || x === undefined ? '' : String(x);
  }

  /* XML escape. The note is XHTML, so only the five XML entities are allowed (no &ndash; etc.). */
  function xesc(s) {
    return str(s)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  /* Keeps the text safe for the CCL caret-quoted parameter and the ASCII-only note:
     drops carets, replaces other non-ASCII with '?', and collapses line breaks. */
  function clean(s) {
    var out = '', i, c;
    s = str(s).replace(/[\r\n\t]+/g, ' ');
    for (i = 0; i < s.length; i++) {
      c = s.charCodeAt(i);
      if (s.charAt(i) === '^') continue;
      out += (c >= 32 && c < 127) ? s.charAt(i) : '?';
    }
    return out;
  }

  /* Note content is a list of blocks, rendered as HTML (preview) or RTF (saved note):
       { h: 'text' }                      heading, bold underlined
       { sub: 'text' }                    bold line
       { p: 'text' }                      plain line
       { kv: [[label, value], ...] }      one line, bold labels ("Indication: ___  Goal: ...")
       { ul: [[label, value], ...] }      bullet list "label: value"
       { table: { head: [...], rows: [[cell, ...], ...], empty: 'text', borders: true } }
           a cell is text or { t: 'text', flag: true } (flagged results show in red)
       { gap: true }                      blank line
     data = { blocks: [...] } */

  function cellText(c) {
    return c !== null && typeof c === 'object' ? str(c.t) : str(c);
  }

  function cellFlag(c) {
    return c !== null && typeof c === 'object' && !!c.flag;
  }

  function blocksOf(data) {
    return (data && data.blocks) || [];
  }

  function buildBody(data) {
    var h = '', list = blocksOf(data), i, j, k, b, t, row, c;
    for (i = 0; i < list.length; i++) {
      b = list[i];
      if (!b) continue;
      if (b.h !== undefined) {
        h += '<p><b><u>' + xesc(clean(b.h)) + '</u></b></p>';
      } else if (b.sub !== undefined) {
        h += '<p><b>' + xesc(clean(b.sub)) + '</b></p>';
      } else if (b.p !== undefined) {
        h += '<p>' + xesc(clean(b.p)) + '</p>';
      } else if (b.kv) {
        h += '<p>';
        for (j = 0; j < b.kv.length; j++) {
          h += (j ? '&#160;&#160;&#160;' : '') + '<b>' + xesc(clean(b.kv[j][0])) + ':</b> ' + xesc(clean(b.kv[j][1]));
        }
        h += '</p>';
      } else if (b.ul) {
        if (!b.ul.length) continue;
        h += '<ul>';
        for (j = 0; j < b.ul.length; j++) h += '<li>' + xesc(clean(b.ul[j][0])) + ': ' + xesc(clean(b.ul[j][1])) + '</li>';
        h += '</ul>';
      } else if (b.table) {
        t = b.table;
        if (!t.rows || !t.rows.length) {
          h += '<p>' + xesc(clean(t.empty || 'No qualifying data available.')) + '</p>';
          continue;
        }
        h += '<table' + (t.borders === false ? '' : ' border="1"') + ' cellpadding="2" cellspacing="0">';
        if (t.head && t.head.length) {
          h += '<tr>';
          for (k = 0; k < t.head.length; k++) h += '<th align="left">' + xesc(clean(t.head[k])) + '</th>';
          h += '</tr>';
        }
        for (j = 0; j < t.rows.length; j++) {
          row = t.rows[j];
          h += '<tr>';
          for (k = 0; k < row.length; k++) {
            c = row[k];
            h += '<td>' + (cellFlag(c) ? '<span style="color:red">' : '') + xesc(clean(cellText(c))) + (cellFlag(c) ? '</span>' : '') + '</td>';
          }
          h += '</tr>';
        }
        h += '</table>';
      } else if (b.gap) {
        h += '<p>&#160;</p>';
      }
    }
    return h;
  }

  /* RTF escape: backslash and braces are RTF control characters. */
  function resc(s) {
    return str(s).replace(/\\/g, '\\\\').replace(/\{/g, '\\{').replace(/\}/g, '\\}');
  }

  var RTF_WIDTH = 9360; /* 6.5 inches in twips */
  var RTF_BORDER = '\\clbrdrt\\brdrs\\brdrw10\\clbrdrl\\brdrs\\brdrw10\\clbrdrb\\brdrs\\brdrw10\\clbrdrr\\brdrs\\brdrw10';

  /* One RTF table row. widths are fractions of RTF_WIDTH. */
  function rtfRow(cells, widths, borders, bold) {
    var r = '\\trowd\\trgaph70\\trleft0', x = 0, k, c, txt;
    for (k = 0; k < cells.length; k++) {
      x += Math.round(RTF_WIDTH * widths[k]);
      r += (borders ? RTF_BORDER : '') + '\\cellx' + x;
    }
    r += ' ';
    for (k = 0; k < cells.length; k++) {
      c = cells[k];
      txt = resc(clean(cellText(c)));
      if (cellFlag(c)) txt = '\\cf2 ' + txt + '\\cf0 ';
      r += '\\pard\\intbl ' + (bold ? '\\b ' + txt + '\\b0 ' : txt) + '\\cell ';
    }
    return r + '\\row ';
  }

  function tableWidths(t, n) {
    var w = [], k;
    if (t.widths && t.widths.length === n) return t.widths;
    for (k = 0; k < n; k++) w.push(1 / n);
    return w;
  }

  /* Same content as buildBody, as an RTF body fragment. pha_vanc_note_save adds the header,
     the font table, and the color table (\\cf2 = red). */
  function buildRtf(data) {
    var r = '', list = blocksOf(data), i, j, b, t, n, w, borders;
    for (i = 0; i < list.length; i++) {
      b = list[i];
      if (!b) continue;
      if (b.h !== undefined) {
        r += '\\pard\\b\\ul ' + resc(clean(b.h)) + '\\ul0\\b0\\par ';
      } else if (b.sub !== undefined) {
        r += '\\pard\\b ' + resc(clean(b.sub)) + '\\b0\\par ';
      } else if (b.p !== undefined) {
        r += '\\pard ' + resc(clean(b.p)) + '\\par ';
      } else if (b.kv) {
        r += '\\pard ';
        for (j = 0; j < b.kv.length; j++) {
          r += (j ? '   ' : '') + '\\b ' + resc(clean(b.kv[j][0])) + ':\\b0  ' + resc(clean(b.kv[j][1]));
        }
        r += '\\par ';
      } else if (b.ul) {
        for (j = 0; j < b.ul.length; j++) {
          r += '\\pard\\li360\\fi-180 \\bullet  ' + resc(clean(b.ul[j][0])) + ': ' + resc(clean(b.ul[j][1])) + '\\par ';
        }
      } else if (b.table) {
        t = b.table;
        if (!t.rows || !t.rows.length) {
          r += '\\pard ' + resc(clean(t.empty || 'No qualifying data available.')) + '\\par ';
          continue;
        }
        n = t.head && t.head.length ? t.head.length : t.rows[0].length;
        w = tableWidths(t, n);
        borders = t.borders !== false;
        if (t.head && t.head.length) r += rtfRow(t.head, w, borders, true);
        for (j = 0; j < t.rows.length; j++) r += rtfRow(t.rows[j], w, borders, false);
        r += '\\pard ';
      } else if (b.gap) {
        r += '\\pard\\par ';
      }
    }
    return r;
  }

  /* cnvtrectojson keys may arrive upper case or camelCase; compare without case or underscores. */
  function pick(obj, name) {
    var want = name.toLowerCase().replace(/_/g, ''), k;
    if (!obj || typeof obj !== 'object') return undefined;
    for (k in obj) {
      if (Object.prototype.hasOwnProperty.call(obj, k) && k.toLowerCase().replace(/_/g, '') === want) return obj[k];
    }
    return undefined;
  }

  function parseReply(text) {
    var t = str(text), a = t.indexOf('{'), b = t.lastIndexOf('}'), o, inner;
    if (a < 0 || b < a) return { status: 'F', message: 'The save program returned no reply.', eventId: 0, srvMissing: '', docText: '' };
    try {
      o = JSON.parse(t.substring(a, b + 1));
    } catch (e) {
      return { status: 'F', message: 'The save program reply could not be read.', eventId: 0, srvMissing: '', docText: '' };
    }
    inner = pick(o, 'rep');
    if (inner && typeof inner === 'object') o = inner;
    return {
      status: str(pick(o, 'status')).toUpperCase(),
      message: str(pick(o, 'message')),
      eventId: parseFloat(pick(o, 'event_id')) || 0,
      srvMissing: str(pick(o, 'srv_missing')),
      docText: str(pick(o, 'doc_text'))
    };
  }

  function inPowerChart() {
    try {
      return typeof window !== 'undefined' && !!window.external && typeof window.external.XMLCclRequest !== 'undefined';
    } catch (e) {
      return false;
    }
  }

  /* mode is 'SAVE' or 'DRYRUN'. Synchronous, like the med request alert. */
  function fail(msg) {
    return { status: 'F', message: msg, eventId: 0, srvMissing: '', docText: '', program: '' };
  }

  /* One synchronous XMLCclRequest. Returns { status, text } or { error }. */
  function callCcl(program, params) {
    var req, out;
    try {
      req = window.external.XMLCclRequest();
      req.open('GET', program, false);
      req.send(params);
      out = { status: req.status, text: req.responseText };
    } catch (e) {
      out = { error: e && e.message ? e.message : 'unknown error' };
    } finally {
      try {
        if (req && req.cleanup) req.cleanup();
      } catch (e2) { /* ignore */ }
    }
    return out;
  }

  function buildParams(opts, mode, body) {
    return '^MINE^,' + Number(opts.personId) + ',' + Number(opts.encntrId) + ',^' + mode + '^,^' + body + '^';
  }

  /* mode is 'SAVE' or 'DRYRUN'. Synchronous, like the med request alert.
     HTTP 492 means CCL did not run the program. The program is compiled in group1
     (discovery query 12), so on 492 the name is retried with :GROUP1. If that also returns 492,
     a DRYRUN with a one-line body tells a name problem from a parameter problem. */
  function save(opts, body, mode) {
    var base = opts.program || DEFAULT_PROGRAM, names = [base], i, r, res, probe;
    if (!inPowerChart()) return fail('Not running in PowerChart.');
    if (body.length > MAX_BODY) return fail('The note is too long to save.');
    if (base.indexOf(':') < 0) names.push(base + ':GROUP1');
    for (i = 0; i < names.length; i++) {
      r = callCcl(names[i], buildParams(opts, mode, body));
      if (r.error) return fail('The save program ' + names[i] + ' could not be called: ' + r.error);
      if (r.status !== 492) break;
    }
    if (r.status === 200) {
      res = parseReply(r.text);
      res.program = names[i];
      return res;
    }
    if (r.status !== 492) return fail('The save program ' + names[i] + ' failed (HTTP ' + r.status + ').');
    probe = callCcl(base, buildParams(opts, 'DRYRUN', 'test\\par '));
    if (probe.status === 200) {
      return fail('CCL found ' + base + ' (a one-line test call worked) but returned HTTP 492 for the note text. ' +
        'The note parameter is the problem, not the program name.');
    }
    return fail('CCL could not run ' + names.join(' or ') + ' (HTTP 492). Test call: ' +
      (probe.error ? probe.error : 'HTTP ' + probe.status) + '.');
  }

  /* Parameters for MPAGES_EVENT("CLINICALNOTE") (MPages Development Wiki):
     personId|encntrId|[eventId]|windowTitle|viewOptionFlags|viewName|viewSeq|compName|compSeq
     eventId must be the view_level 1 document (the MDOC parent the save program returns).
     Flags 7 = menu bar (1) + buttons (2) + toolbar (4); 16 (view only) is left off so the
     pvNotes.ModifyDocument preference decides whether the note can be modified.
     View/comp values that match no tab load the default Clinical Notes preferences. */
  function clinicalNoteParams(opts, eventId) {
    var title = clean(opts.windowTitle || 'Pharmacy Progress Note').replace(/[|\[\]"]/g, ' ');
    return [Math.round(Number(opts.personId)), Math.round(Number(opts.encntrId)),
      '[' + Math.round(Number(eventId)) + ']', title, 7, 'CLINNOTES', 0, 'CLINNOTES', 0].join('|');
  }

  /* Opens the saved note in the Clinical Notes window. Returns '' or an error message. */
  function openClinicalNote(opts, eventId) {
    try {
      if (typeof window.MPAGES_EVENT === 'undefined') return 'MPAGES_EVENT is not available in this view.';
      window.MPAGES_EVENT('CLINICALNOTE', clinicalNoteParams(opts, eventId));
      return '';
    } catch (e) {
      return 'The note could not be opened: ' + (e && e.message ? e.message : 'unknown error');
    }
  }

  /* TEST (11/20/2026): opens the RTF clinical note in Dynamic Documentation, as version 1.2.2
     did, to see whether DynDoc can open a non-DynDoc note. If the DYNDOC object is missing or
     the call throws, falls back to the Clinical Notes window. A DynDoc error dialog does not
     throw, so it cannot be caught here. Returns { how: 'DYNDOC' | 'CLINICALNOTE', error }. */
  function openNote(opts, eventId) {
    var dd, err;
    try {
      dd = window.external.DiscernObjectFactory('DYNDOC');
      dd.ModifyExistingDocumentByEventId(Number(opts.personId), Number(opts.encntrId), Number(eventId));
      return { how: 'DYNDOC', error: '' };
    } catch (e) {
      err = 'Dynamic Documentation: ' + (e && e.message ? e.message : 'unknown error') + '.';
    }
    return { how: 'CLINICALNOTE', error: openClinicalNote(opts, eventId), dynDocError: err };
  }

  var api = {
    MAX_BODY: MAX_BODY,
    xesc: xesc,
    resc: resc,
    clean: clean,
    buildBody: buildBody,
    buildRtf: buildRtf,
    parseReply: parseReply,
    inPowerChart: inPowerChart,
    save: save,
    clinicalNoteParams: clinicalNoteParams,
    openClinicalNote: openClinicalNote,
    openNote: openNote
  };

  if (typeof window !== 'undefined') window.PhaVancNote = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})();

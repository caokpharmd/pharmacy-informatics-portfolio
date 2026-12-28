/* Vancomycin AUC pharmacokinetics. Port of the AUC Calculator workbook. ES5 / IE10. */
(function () {
  'use strict';

  var KE_MATZKE = 'matzke';
  var KE_CRCLVD = 'crclvd';
  var ERR_DOSE_BEFORE_PEAK = 'Dose between peak and trough must be before the peak';
  var ERR_DOSE_BEFORE_TROUGH = 'Dose before trough must be before the trough';

  function finiteOrNull(x) {
    if (typeof x !== 'number' || !isFinite(x)) return null;
    return x;
  }

  function trim(s) {
    return String(s).replace(/^\s+|\s+$/g, '');
  }

  function num(x) {
    var n;
    if (x === undefined || x === null || x === '') return null;
    if (typeof x === 'number') return isFinite(x) ? x : null;
    if (typeof x === 'string') {
      if (trim(x) === '') return null;
      n = parseFloat(x);
      return typeof n === 'number' && isFinite(n) ? n : null;
    }
    return null;
  }

  function isBlank(x) {
    return x === undefined || x === null || x === '';
  }

  function expFinite(x) {
    var e;
    if (typeof x !== 'number' || !isFinite(x)) return null;
    e = Math.exp(x);
    return typeof e === 'number' && isFinite(e) ? e : null;
  }

  function scrubNumbers(values) {
    var k, x;
    for (k in values) {
      if (Object.prototype.hasOwnProperty.call(values, k)) {
        x = values[k];
        if (typeof x === 'number' && !isFinite(x)) values[k] = null;
      }
    }
  }

  function joinList(items) {
    return items.join(', ');
  }

  function ibw(sex, heightCm) {
    var over, v;
    sex = num(sex);
    heightCm = num(heightCm);
    if (sex === null || heightCm === null) return null;
    over = (heightCm / 2.54) - 60;
    if (sex === 0) v = 45.5 + 2.3 * over;
    else if (sex === 1) v = 50 + 2.3 * over;
    else return null;
    return finiteOrNull(v);
  }

  function adjbw(tbw, ibwKg) {
    tbw = num(tbw);
    ibwKg = num(ibwKg);
    if (tbw === null || ibwKg === null) return null;
    return finiteOrNull(0.4 * (tbw - ibwKg) + ibwKg);
  }

  function bmi(tbw, heightCm) {
    var meters;
    tbw = num(tbw);
    heightCm = num(heightCm);
    if (tbw === null || heightCm === null || heightCm === 0) return null;
    meters = heightCm / 100;
    return finiteOrNull(tbw / (meters * meters));
  }

  function crcl(age, weightKg, scr, sex) {
    var factor;
    age = num(age);
    weightKg = num(weightKg);
    scr = num(scr);
    sex = num(sex);
    if (age === null || weightKg === null || scr === null || sex === null) return null;
    if (scr === 0) return null;
    if (sex === 1) factor = 1;
    else if (sex === 0) factor = 0.85;
    else return null;
    return finiteOrNull((140 - age) * weightKg * factor / 72 / scr);
  }

  function roundTo(x, step) {
    var q, n;
    x = num(x);
    step = num(step);
    if (x === null || step === null || step === 0) return null;
    q = x / step;
    if (!isFinite(q)) return null;
    // Half away from zero, matching Excel ROUND for ties.
    if (q >= 0) n = Math.floor(q + 0.5);
    else n = Math.ceil(q - 0.5);
    return finiteOrNull(n * step);
  }

  function ssPeak(dose, tinf, tau, ke, vd) {
    var eInf, eTau, den;
    dose = num(dose);
    tinf = num(tinf);
    tau = num(tau);
    ke = num(ke);
    vd = num(vd);
    if (dose === null || tinf === null || tau === null || ke === null || vd === null) return null;
    if (tinf <= 0 || tau <= 0 || ke <= 0 || vd <= 0) return null;
    eInf = expFinite(-ke * tinf);
    eTau = expFinite(-ke * tau);
    if (eInf === null || eTau === null) return null;
    den = tinf * vd * ke * (1 - eTau);
    if (!isFinite(den) || den === 0) return null;
    // Initial Dose!C27
    return finiteOrNull(dose * (1 - eInf) / den);
  }

  function ssTrough(peak, ke, tau, tinf) {
    var e;
    peak = num(peak);
    ke = num(ke);
    tau = num(tau);
    tinf = num(tinf);
    if (peak === null || ke === null || tau === null || tinf === null) return null;
    e = expFinite(-ke * (tau - tinf));
    if (e === null) return null;
    // Initial Dose!C26
    return finiteOrNull(peak * e);
  }

  function aucInfusionTrap(cmax, cmin, tinf) {
    if (cmax === null || cmin === null || tinf === null) return null;
    // Calculations!B2
    return finiteOrNull(tinf * (cmax + cmin) / 2);
  }

  function aucEliminationLog(cmax, cmin, tinf, tau) {
    if (cmax === null || cmin === null || tinf === null || tau === null) return null;
    if (cmax <= 0 || cmin <= 0 || cmax === cmin) return null;
    // Calculations!B3
    return finiteOrNull((cmax - cmin) * (tau - tinf) / Math.log(cmax / cmin));
  }

  function auc24(cmax, cmin, tinf, tau) {
    var inf, elim;
    cmax = num(cmax);
    cmin = num(cmin);
    tinf = num(tinf);
    tau = num(tau);
    inf = aucInfusionTrap(cmax, cmin, tinf);
    elim = aucEliminationLog(cmax, cmin, tinf, tau);
    if (inf === null || elim === null || tau === null || tau === 0) return null;
    // Initial Dose!C25
    return finiteOrNull((inf + elim) * 24 / tau);
  }

  function blankInitial() {
    return {
      ibw: null,
      adjbw: null,
      bmi: null,
      crclIbw: null,
      crclAdjbw: null,
      crclTbw: null,
      crclUsed: null,
      crclBasis: null,
      ke: null,
      halfLife: null,
      vd: null,
      vdBasis: null,
      vdCritIll: null,
      cl: null,
      clBasis: null,
      isObese: null,
      ldObese: null,
      ldLow: null,
      ldHigh: null,
      ldLowRounded: null,
      ldHighRounded: null,
      tdd: null,
      suggestedMd: null,
      peak: null,
      trough: null,
      auc24: null,
      aucInfusion: null,
      aucElimination: null
    };
  }

  function blankRevision() {
    return {
      endOfInfusion: null,
      hrsEndInfusionToPeak: null,
      hrsDoseToTrough: null,
      hrsDoseToPeak: null,
      hrsPeakToTroughForKe: null,
      ke: null,
      halfLife: null,
      truePeak: null,
      trueTrough: null,
      vd: null,
      cl: null,
      aucInfusion: null,
      aucElimination: null,
      auc24: null,
      newTdd: null,
      suggestedNewMd: null,
      newPeak: null,
      newTrough: null,
      newAuc24: null,
      newAucInfusion: null,
      newAucElimination: null
    };
  }

  function normKeEq(raw) {
    var s;
    if (isBlank(raw)) return null;
    s = trim(String(raw));
    if (s === KE_MATZKE || s === KE_CRCLVD) return s;
    return null;
  }

  function formatNum(x) {
    var r, s, dot;
    r = Math.round(x * 1000) / 1000;
    s = String(r);
    dot = s.indexOf('.');
    if (dot === -1) return s;
    while (s.length > dot + 1 && s.charAt(s.length - 1) === '0') s = s.substring(0, s.length - 1);
    if (s.charAt(s.length - 1) === '.') s = s.substring(0, s.length - 1);
    return s;
  }

  function initial(p) {
    var errors, warnings, v, age, heightCm, tbw, sex, scr, targetAuc, critIll;
    var keEq, keRaw, manualCrcl, manualVd, md, tau, tinf;
    var missing, block, sexBad, dosingBlock, elim, core;

    errors = [];
    warnings = [];
    v = blankInitial();
    if (!p || typeof p !== 'object') p = {};

    age = num(p.age);
    heightCm = num(p.heightCm);
    tbw = num(p.tbw);
    sex = num(p.sex);
    scr = num(p.scr);
    targetAuc = num(p.targetAuc);
    critIll = num(p.critIll);
    keRaw = p.keEq;
    keEq = normKeEq(keRaw);
    manualCrcl = num(p.manualCrcl);
    manualVd = num(p.manualVd);
    md = num(p.md);
    tau = num(p.tau);
    tinf = num(p.tinf);

    missing = [];
    block = false;
    sexBad = false;
    if (age === null) missing.push('Age');
    if (heightCm === null) missing.push('Height');
    if (tbw === null) missing.push('Total body weight');
    if (isBlank(p.sex)) missing.push('Sex');
    else if (sex !== 0 && sex !== 1) sexBad = true;
    if (scr === null) missing.push('Serum creatinine');
    if (isBlank(keRaw)) missing.push('Ke equation');
    else if (keEq === null) {
      errors.push('Ke equation must be matzke or crclvd.');
      block = true;
    }
    if (targetAuc === null) missing.push('Target AUC');
    if (missing.length) {
      errors.push('Missing required inputs: ' + joinList(missing) + '.');
      block = true;
    }
    if (sexBad) {
      errors.push('Sex must be 1 (male) or 0 (female).');
      block = true;
    }
    if (scr !== null && scr <= 0) {
      errors.push('Serum creatinine must be greater than 0.');
      block = true;
    }
    if (heightCm !== null && heightCm <= 0) {
      errors.push('Height must be greater than 0.');
      block = true;
    }
    if (tbw !== null && tbw <= 0) {
      errors.push('Total body weight must be greater than 0.');
      block = true;
    }

    if ((sex === 0 || sex === 1) && heightCm !== null) v.ibw = ibw(sex, heightCm);
    if (v.ibw !== null && tbw !== null) v.adjbw = adjbw(tbw, v.ibw);
    if (tbw !== null && heightCm !== null) v.bmi = bmi(tbw, heightCm);
    if (v.ibw !== null && tbw !== null) v.isObese = tbw > 1.2 * v.ibw;

    if (age !== null && scr !== null && scr !== 0 && (sex === 0 || sex === 1)) {
      if (v.ibw !== null) v.crclIbw = crcl(age, v.ibw, scr, sex);
      if (v.adjbw !== null) v.crclAdjbw = crcl(age, v.adjbw, scr, sex);
      if (tbw !== null) v.crclTbw = crcl(age, tbw, scr, sex);
    }

    if (manualCrcl !== null) {
      v.crclUsed = manualCrcl;
      v.crclBasis = 'Manual';
    } else if (tbw !== null && v.ibw !== null) {
      // Initial Dose!H5
      if (tbw > 1.2 * v.ibw) {
        v.crclUsed = v.crclAdjbw;
        v.crclBasis = 'AdjBW';
      } else if (tbw < v.ibw) {
        v.crclUsed = v.crclTbw;
        v.crclBasis = 'TBW';
      } else {
        v.crclUsed = v.crclIbw;
        v.crclBasis = 'IBW';
      }
    }

    if (manualVd !== null) {
      v.vd = manualVd;
      v.vdBasis = 'Manual';
    } else if (v.bmi !== null && tbw !== null) {
      // Initial Dose!H9
      if (v.bmi >= 30 && v.bmi < 40) {
        v.vd = finiteOrNull(0.6 * tbw);
        v.vdBasis = '0.6 L/kg x TBW (BMI 30-39.9)';
      } else if (v.bmi >= 40) {
        v.vd = finiteOrNull(0.5 * tbw);
        v.vdBasis = '0.5 L/kg x TBW (BMI >= 40)';
      } else {
        v.vd = finiteOrNull(0.7 * tbw);
        v.vdBasis = '0.7 L/kg x TBW';
      }
    }

    // Initial Dose!H10 - display only, not used for Ke, clearance, or predictions.
    if (critIll === 1 && tbw !== null) {
      v.vdCritIll = finiteOrNull(0.9 * tbw);
      if (manualVd === null && v.vdCritIll !== null) {
        warnings.push('Critically ill: consider entering ' + formatNum(v.vdCritIll) + ' L (0.9 L/kg x TBW) in Manual Vd.');
      }
    }

    if (v.crclUsed !== null && keEq === KE_MATZKE) {
      // Initial Dose!H7
      v.ke = finiteOrNull(0.00083 * v.crclUsed + 0.0044);
    } else if (v.crclUsed !== null && keEq === KE_CRCLVD && v.vd !== null && v.vd !== 0) {
      v.ke = finiteOrNull(v.crclUsed * 0.06 / v.vd);
    }
    // Initial Dose!H8 uses 0.693, not LN(2).
    if (v.ke !== null && v.ke !== 0) v.halfLife = finiteOrNull(0.693 / v.ke);

    if (keEq === KE_CRCLVD && v.crclUsed !== null) {
      v.cl = finiteOrNull(v.crclUsed * 0.06);
      if (v.cl !== null) v.clBasis = 'CrCl';
    } else if (keEq === KE_MATZKE && v.isObese === true && age !== null && scr !== null && tbw !== null && tbw > 0 && (sex === 0 || sex === 1)) {
      // Initial Dose!H12 Crass obese clearance
      v.cl = finiteOrNull(9.656 - (0.078 * age) - (2.009 * scr) + (1.09 * sex) + (0.04 * Math.pow(tbw, 0.75)));
      if (v.cl !== null) v.clBasis = 'Crass (obese)';
    } else if (keEq === KE_MATZKE && v.isObese === false && v.ke !== null && v.vd !== null) {
      v.cl = finiteOrNull(v.ke * v.vd);
      if (v.cl !== null) v.clBasis = 'Ke x Vd';
    }

    if (v.bmi !== null && tbw !== null) {
      v.ldObese = v.bmi >= 30;
      if (v.ldObese) {
        v.ldLow = finiteOrNull(20 * tbw);
        v.ldHigh = finiteOrNull(25 * tbw);
      } else {
        v.ldLow = finiteOrNull(25 * tbw);
        v.ldHigh = finiteOrNull(35 * tbw);
      }
      v.ldLowRounded = roundTo(v.ldLow, 250);
      v.ldHighRounded = roundTo(v.ldHigh, 250);
    }

    if (v.cl !== null && targetAuc !== null) v.tdd = finiteOrNull(v.cl * targetAuc);
    if (v.tdd !== null && tau !== null && tau > 0) v.suggestedMd = roundTo(v.tdd * tau / 24, 250);

    dosingBlock = false;
    if (tinf !== null && tau !== null && tinf >= tau) {
      errors.push('Infusion time must be shorter than the dosing interval.');
      dosingBlock = true;
    }
    if (tinf !== null && tinf <= 0) {
      errors.push('Infusion time must be greater than 0.');
      dosingBlock = true;
    }
    if (tau !== null && tau <= 0) {
      errors.push('Dosing interval must be greater than 0.');
      dosingBlock = true;
    }

    if (!dosingBlock && md !== null && tau !== null && tinf !== null && v.ke !== null && v.vd !== null && v.ke > 0 && v.vd > 0) {
      v.peak = ssPeak(md, tinf, tau, v.ke, v.vd);
      if (v.peak !== null) v.trough = ssTrough(v.peak, v.ke, tau, tinf);
      if (v.peak !== null && v.trough !== null) {
        v.aucInfusion = aucInfusionTrap(v.peak, v.trough, tinf);
        v.aucElimination = aucEliminationLog(v.peak, v.trough, tinf, tau);
        elim = v.aucElimination;
        if (v.aucInfusion !== null && elim !== null && tau !== 0) {
          v.auc24 = finiteOrNull((v.aucInfusion + elim) * 24 / tau);
        }
      }
    }

    if (targetAuc !== null && (targetAuc < 400 || targetAuc > 600)) {
      warnings.push('Target AUC is outside 400-600 mg*h/L.');
    }
    if (v.auc24 !== null && (v.auc24 < 400 || v.auc24 > 600)) {
      errors.push('Predicted AUC24 is outside 400-600 mg*h/L.');
    }

    scrubNumbers(v);
    core = v.ke !== null && v.vd !== null && v.cl !== null && v.tdd !== null && v.crclUsed !== null;
    if (!core && !block) {
      errors.push('Unable to compute clearance and elimination rate from these inputs.');
      block = true;
    }
    return { ok: core && !block, errors: errors, warnings: warnings, values: v };
  }

  function toMs(d) {
    var t;
    if (isBlank(d)) return null;
    if (typeof d === 'number') return isFinite(d) ? d : null;
    if (typeof d === 'object' && d !== null && typeof d.getTime === 'function') {
      t = d.getTime();
      return typeof t === 'number' && isFinite(t) ? t : null;
    }
    return null;
  }

  function revision(p) {
    var errors, warnings, v;
    var targetAuc, peak, trough, tdd, tau, tinf, newMd, newTau, newTinf;
    var troughMs, peakMs, betweenMs, beforeMs;
    var missingCore, block, levelsOk, regimenOk, newOk;
    var endMs, eInf, doseAmt, numer, den, decay, eNewInf, eNewTau, denP;
    var tauForSuggest, core;

    errors = [];
    warnings = [];
    v = blankRevision();
    if (!p || typeof p !== 'object') p = {};

    targetAuc = num(p.targetAuc);
    peak = num(p.peak);
    trough = num(p.trough);
    tdd = num(p.tdd);
    tau = num(p.tau);
    tinf = num(p.tinf);
    newMd = num(p.newMd);
    newTau = num(p.newTau);
    newTinf = num(p.newTinf);
    troughMs = toMs(p.troughDt);
    peakMs = toMs(p.peakDt);
    betweenMs = toMs(p.doseBetweenDt);
    beforeMs = toMs(p.doseBeforeTroughDt);

    missingCore = [];
    if (peak === null) missingCore.push('Measured peak');
    if (trough === null) missingCore.push('Measured trough');
    if (tdd === null) missingCore.push('Current total daily dose');
    if (tau === null) missingCore.push('Dosing interval');
    if (tinf === null) missingCore.push('Infusion time');
    if (troughMs === null) missingCore.push('Trough date/time');
    if (peakMs === null) missingCore.push('Peak date/time');
    if (betweenMs === null) missingCore.push('Dose between peak and trough');
    if (beforeMs === null) missingCore.push('Dose before trough');
    if (targetAuc === null) missingCore.push('Target AUC');
    block = false;
    if (missingCore.length) {
      errors.push('Missing required inputs: ' + joinList(missingCore) + '.');
      // Target AUC is required for the new TDD, not for Ke from the levels.
      if (!(missingCore.length === 1 && missingCore[0] === 'Target AUC')) block = true;
    }

    regimenOk = true;
    if (tinf !== null && tau !== null && tinf >= tau) {
      errors.push('Infusion time must be shorter than the dosing interval.');
      regimenOk = false;
    }
    if (tinf !== null && tinf <= 0) {
      errors.push('Infusion time must be greater than 0.');
      regimenOk = false;
    }
    if (tau !== null && tau <= 0) {
      errors.push('Dosing interval must be greater than 0.');
      regimenOk = false;
    }

    levelsOk = !block;
    if (peak !== null && trough !== null && trough >= peak) {
      errors.push('Measured trough must be lower than the measured peak.');
      levelsOk = false;
    } else if (trough !== null && trough <= 0) {
      errors.push('Measured trough must be greater than 0.');
      levelsOk = false;
    }
    if (peak !== null && peak <= 0) {
      errors.push('Measured peak must be greater than 0.');
      levelsOk = false;
    }

    if (betweenMs !== null && peakMs !== null && betweenMs >= peakMs) {
      errors.push(ERR_DOSE_BEFORE_PEAK);
      levelsOk = false;
    }
    if (beforeMs !== null && troughMs !== null && beforeMs >= troughMs) {
      errors.push(ERR_DOSE_BEFORE_TROUGH);
      levelsOk = false;
    }

    if (betweenMs !== null && tinf !== null) {
      endMs = betweenMs + tinf * 3600000;
      if (isFinite(endMs)) v.endOfInfusion = new Date(endMs);
    }
    if (v.endOfInfusion !== null && peakMs !== null) {
      v.hrsEndInfusionToPeak = finiteOrNull((peakMs - v.endOfInfusion.getTime()) / 3600000);
    }
    if (troughMs !== null && beforeMs !== null) {
      v.hrsDoseToTrough = finiteOrNull((troughMs - beforeMs) / 3600000);
    }
    if (peakMs !== null && betweenMs !== null) {
      v.hrsDoseToPeak = finiteOrNull((peakMs - betweenMs) / 3600000);
    }
    if (v.hrsDoseToTrough !== null && v.hrsDoseToPeak !== null) {
      v.hrsPeakToTroughForKe = finiteOrNull(v.hrsDoseToTrough - v.hrsDoseToPeak);
    }
    if (v.hrsPeakToTroughForKe !== null && v.hrsPeakToTroughForKe <= 0) {
      errors.push('Time from peak to trough used for Ke must be greater than 0.');
      levelsOk = false;
    }
    if (v.hrsEndInfusionToPeak !== null && v.hrsEndInfusionToPeak < 0) {
      warnings.push('Peak was drawn before the infusion ended.');
    }

    if (levelsOk && peak !== null && trough !== null && peak > trough && trough > 0 && v.hrsPeakToTroughForKe !== null && v.hrsPeakToTroughForKe > 0) {
      // Revision Dose!F5
      v.ke = finiteOrNull(Math.log(peak / trough) / v.hrsPeakToTroughForKe);
      if (v.ke !== null && v.ke !== 0) v.halfLife = finiteOrNull(0.693 / v.ke);
      if (v.ke !== null && v.hrsEndInfusionToPeak !== null) {
        eInf = expFinite(-v.ke * v.hrsEndInfusionToPeak);
        if (eInf !== null && eInf !== 0) v.truePeak = finiteOrNull(peak / eInf);
      }
    }

    if (v.ke !== null && v.ke > 0 && v.truePeak !== null && regimenOk && tau !== null && tinf !== null) {
      v.trueTrough = finiteOrNull(v.truePeak * Math.exp(-v.ke * (tau - tinf)));
      if (v.trueTrough !== null && tdd !== null && tinf > 0) {
        // Revision Dose!F7
        doseAmt = tdd / 24 * tau;
        decay = Math.exp(-v.ke * tinf);
        if (isFinite(decay)) {
          numer = doseAmt * (1 - decay);
          den = tinf * v.ke * (v.truePeak - v.trueTrough * decay);
          if (isFinite(numer) && isFinite(den) && den !== 0) v.vd = finiteOrNull(numer / den);
        }
      }
      if (v.vd !== null) v.cl = finiteOrNull(v.vd * v.ke);
      if (v.trueTrough !== null) {
        v.aucInfusion = aucInfusionTrap(v.truePeak, v.trueTrough, tinf);
        // Calculations!B13 - not the log-trapezoid used on the initial sheet.
        v.aucElimination = finiteOrNull((v.truePeak - v.trueTrough) / v.ke);
        if (v.aucInfusion !== null && v.aucElimination !== null && tau !== 0) {
          v.auc24 = finiteOrNull((v.aucInfusion + v.aucElimination) * 24 / tau);
        }
      }
      if (tdd !== null && targetAuc !== null && v.auc24 !== null && v.auc24 !== 0) {
        v.newTdd = finiteOrNull(tdd * (targetAuc / v.auc24));
      }
      tauForSuggest = newTau !== null ? newTau : tau;
      if (v.newTdd !== null && tauForSuggest !== null && tauForSuggest > 0) {
        v.suggestedNewMd = roundTo(v.newTdd * tauForSuggest / 24, 250);
      }

      newOk = newMd !== null && newTau !== null && newTinf !== null && v.cl !== null && v.ke > 0;
      if (newTinf !== null && newTau !== null && newTinf >= newTau) {
        errors.push('New infusion time must be shorter than the new dosing interval.');
        newOk = false;
      }
      if (newTinf !== null && newTinf <= 0) newOk = false;
      if (newTau !== null && newTau <= 0) newOk = false;
      if (newOk && v.cl !== 0) {
        // Revision Dose!C28
        eNewInf = expFinite(-v.ke * newTinf);
        eNewTau = expFinite(-v.ke * newTau);
        if (eNewInf !== null && eNewTau !== null) {
          denP = v.cl * newTinf * (1 - eNewTau);
          if (isFinite(denP) && denP !== 0) {
            v.newPeak = finiteOrNull(newMd * (1 - eNewInf) / denP);
          }
        }
        if (v.newPeak !== null) v.newTrough = ssTrough(v.newPeak, v.ke, newTau, newTinf);
        if (v.newPeak !== null && v.newTrough !== null) {
          // Calculations!B6, Calculations!B7
          v.newAucInfusion = aucInfusionTrap(v.newPeak, v.newTrough, newTinf);
          v.newAucElimination = finiteOrNull((v.newPeak - v.newTrough) / v.ke);
          if (v.newAucInfusion !== null && v.newAucElimination !== null && newTau !== 0) {
            v.newAuc24 = finiteOrNull((v.newAucInfusion + v.newAucElimination) * 24 / newTau);
          }
        }
      }
    }

    if (targetAuc !== null && (targetAuc < 400 || targetAuc > 600)) {
      warnings.push('Target AUC is outside 400-600 mg*h/L.');
    }
    if (v.auc24 !== null && (v.auc24 < 400 || v.auc24 > 600)) {
      warnings.push('Current AUC24 is outside 400-600 mg*h/L.');
    }
    if (v.newAuc24 !== null && (v.newAuc24 < 400 || v.newAuc24 > 600)) {
      warnings.push('New AUC24 is outside 400-600 mg*h/L.');
    }

    scrubNumbers(v);
    core = v.ke !== null && v.vd !== null && v.cl !== null && v.auc24 !== null;
    if (!core && !errors.length) {
      errors.push('Unable to compute pharmacokinetic parameters from these inputs.');
    }
    return { ok: core, errors: errors, warnings: warnings, values: v };
  }

  function isArray(a) {
    return Object.prototype.toString.call(a) === '[object Array]';
  }

  function concOne(dose, ke, vd, t) {
    var s, rate, kvd, during, eInf, eAfter;
    s = t - dose.t;
    if (s < 0) return 0;
    rate = dose.amt / dose.tinf;
    kvd = ke * vd;
    if (!isFinite(rate) || !isFinite(kvd) || kvd === 0) return null;
    if (s <= dose.tinf) {
      during = expFinite(-ke * s);
      if (during === null) return null;
      return finiteOrNull(rate / kvd * (1 - during));
    }
    eInf = expFinite(-ke * dose.tinf);
    eAfter = expFinite(-ke * (s - dose.tinf));
    if (eInf === null || eAfter === null) return null;
    return finiteOrNull(rate / kvd * (1 - eInf) * eAfter);
  }

  function concSum(doses, ke, vd, t) {
    var i, c, sum;
    sum = 0;
    for (i = 0; i < doses.length; i++) {
      c = concOne(doses[i], ke, vd, t);
      if (c === null) return null;
      sum = sum + c;
    }
    return finiteOrNull(sum);
  }

  function uniqSorted(times) {
    var i, out;
    times.sort(function (a, b) {
      if (a < b) return -1;
      if (a > b) return 1;
      return 0;
    });
    out = [];
    for (i = 0; i < times.length; i++) {
      if (!out.length || Math.abs(times[i] - out[out.length - 1]) > 1e-8) out.push(times[i]);
    }
    return out;
  }

  function addTime(times, t, tEnd) {
    if (typeof t !== 'number' || !isFinite(t)) return;
    if (t < -1e-8 || t > tEnd + 1e-8) return;
    if (t < 0) t = 0;
    if (t > tEnd) t = tEnd;
    times.push(t);
  }

  function gridTimes(tEnd, step, extra) {
    var times, t, guard, i;
    times = [];
    t = 0;
    guard = 0;
    while (t <= tEnd + step * 1e-6 && guard < 100000) {
      times.push(t > tEnd ? tEnd : t);
      if (t >= tEnd) break;
      t = t + step;
      guard = guard + 1;
    }
    if (guard >= 100000) return null;
    addTime(times, tEnd, tEnd);
    for (i = 0; i < extra.length; i++) addTime(times, extra[i], tEnd);
    return uniqSorted(times);
  }

  function curve(doses, ke, vd, tEnd, step) {
    var i, d, norm, extra, times, pts, c, tinf, amt, start;
    ke = num(ke);
    vd = num(vd);
    tEnd = num(tEnd);
    step = num(step);
    if (!isArray(doses) || !doses.length) return [];
    if (ke === null || vd === null || tEnd === null || step === null) return [];
    if (ke <= 0 || vd <= 0 || tEnd < 0 || step <= 0) return [];
    norm = [];
    extra = [];
    for (i = 0; i < doses.length; i++) {
      d = doses[i];
      if (!d || typeof d !== 'object') return [];
      start = num(d.t);
      amt = num(d.amt);
      tinf = num(d.tinf);
      if (start === null || amt === null || tinf === null || tinf <= 0) return [];
      norm.push({ t: start, amt: amt, tinf: tinf });
      extra.push(start);
      extra.push(start + tinf);
    }
    times = gridTimes(tEnd, step, extra);
    if (times === null) return [];
    pts = [];
    for (i = 0; i < times.length; i++) {
      c = concSum(norm, ke, vd, times[i]);
      if (c === null) return [];
      pts.push([times[i], c]);
    }
    return pts;
  }

  function ssCurve(dose, tau, tinf, ke, vd, nIntervals, step) {
    var cmax, cmin, n, extra, k, times, pts, i, u, idx, rate, e, c, t;
    dose = num(dose);
    tau = num(tau);
    tinf = num(tinf);
    ke = num(ke);
    vd = num(vd);
    nIntervals = num(nIntervals);
    step = num(step);
    if (dose === null || tau === null || tinf === null || ke === null || vd === null || nIntervals === null || step === null) return [];
    if (dose < 0 || tau <= 0 || tinf <= 0 || tinf >= tau || ke <= 0 || vd <= 0 || step <= 0) return [];
    if (nIntervals < 1 || Math.floor(nIntervals) !== nIntervals) return [];
    n = nIntervals;
    cmax = ssPeak(dose, tinf, tau, ke, vd);
    cmin = ssTrough(cmax, ke, tau, tinf);
    if (cmax === null || cmin === null) return [];
    extra = [];
    for (k = 0; k < n; k++) {
      extra.push(k * tau);
      extra.push(k * tau + tinf);
    }
    extra.push(n * tau);
    times = gridTimes(n * tau, step, extra);
    if (times === null) return [];
    rate = dose / tinf;
    pts = [];
    for (i = 0; i < times.length; i++) {
      t = times[i];
      idx = Math.floor(t / tau + 1e-10);
      if (idx >= n) idx = n - 1;
      if (idx < 0) idx = 0;
      u = t - idx * tau;
      if (u < 0) u = 0;
      if (u <= tinf) {
        e = expFinite(-ke * u);
        if (e === null) return [];
        c = finiteOrNull(cmin * e + rate / (ke * vd) * (1 - e));
      } else {
        e = expFinite(-ke * (u - tinf));
        if (e === null) return [];
        c = finiteOrNull(cmax * e);
      }
      if (c === null) return [];
      pts.push([t, c]);
    }
    return pts;
  }

  var api = {
    KE_MATZKE: KE_MATZKE,
    KE_CRCLVD: KE_CRCLVD,
    ibw: ibw,
    adjbw: adjbw,
    bmi: bmi,
    crcl: crcl,
    ssPeak: ssPeak,
    ssTrough: ssTrough,
    auc24: auc24,
    roundTo: roundTo,
    initial: initial,
    revision: revision,
    curve: curve,
    ssCurve: ssCurve
  };

  if (typeof window !== 'undefined') window.PhaVancPK = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})();

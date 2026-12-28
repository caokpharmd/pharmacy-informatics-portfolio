drop program pha_extinfusion:group1 go
create program pha_extinfusion:group1
/*****************************************************************************
 PHA_EXTINFUSION  extended infusion first dose for cefepime (4 h),
 piperacillin-tazobactam (4 h) and meropenem (3 h).

 For each qualifying extended-infusion order (the parent):
   1. Places a separate Once order of the same drug and dose, Infuse Over
      30 min, priority NOW, start now, with COMMENT_TXT.
   2. Modifies the parent to start one dosing interval later and moves its
      stop date by the same amount. A frequency without INT (every 8 hrs,
      BID, Daily) becomes the matching every N hr INT schedule. A NOW or
      STAT priority becomes Routine.

 $1:
   "<order_id>"  Expert EKS_EXEC_CCL_A on ORDER_EVENT
   "SWEEP"       Ops job: converts every qualifying parent signed in the
                 last MAX_ORDER_AGE (used when Expert logs "deferred")

 A parent qualifies when it is inpatient, Ordered, active, signed within
 MAX_ORDER_AGE, one of the three drugs with that drug's extended Infuse
 Over, not PRN, frequency readable as 6 to 48 h, with no MAR dose of the
 same drug in 24 h, no Once of the same drug over 30 min or 3 min or by
 IV push on the encounter in the last 4 h, and not already converted (an order of the same drug on
 the encounter, ordered at or after the parent, carries COMMENT_TXT).
 COMMENT_TXT is the conversion marker: keep old wording recognized in
 alreadyConverted() if it ever changes.

 Both writes go to OAR 560251 (the path PowerOrders uses) so pharmacy
 Auto-Product Assignment assigns the IV set and products. For the Once,
 OAR requires: a pre-assigned orderId and medOrderTypeCd, the drug
 ingredient alone carrying the ORDER-level synonym (APA adds the
 diluent and IVSETSHELLITEMID), and the format's auto-verify required
 details present even when blank. If 560251 cannot be opened, the write
 falls back to 560201 and the pharmacist selects products by hand.


 Code values below are from this domain's discovery
 (pha_extinfusion_discovery.txt, pha_extinfusion_apa_discovery.txt).
 Do not COMMIT: the order server commits its own writes.
 Every audit line ends with [BUILD_TAG].
*****************************************************************************/

execute crmrtl
execute srvrtl

declare BUILD_TAG = vc with protect, constant("v1.3 2026-12-03")
declare COMMENT_TXT = vc with protect, constant(
  "Infuse first dose over 30 min then extended infusion per renal dosing protocol MM.6.4")
declare MAX_ORDER_AGE = vc with protect, constant("6,H")
declare ADMIN_LOOKBACK = vc with protect, constant("24,H")
declare LOAD_LOOKBACK = vc with protect, constant("4,H")
declare LOAD_INFUSE_MIN = f8 with protect, constant(30.0)
; A Once of the same drug over 3 min, or by IV push with no Infuse Over,
; also counts as the first dose (existingLoadDose).
declare PUSH_INFUSE_MIN = f8 with protect, constant(3.0)
; Site-built IV Bolus route (code set 4001).
declare IV_BOLUS_ROUTE_CD = f8 with protect, constant(273221515.0)
declare WAIT_TRIES = i4 with protect, constant(10)

declare APP_ID = i4 with protect, constant(600005)
declare TASK_ID = i4 with protect, constant(500196)
declare REQ_OAR = i4 with protect, constant(560251)
declare REQ_ORDERWRITE = i4 with protect, constant(560201)

; One catalog_cd per drug (all synonyms share it). Meropenem-vaborbactam
; has its own catalog and is not included.
declare CEFEPIME_CD = f8 with protect, constant(2752723.0)
declare PIPTZO_CD = f8 with protect, constant(2766819.0)
declare MEROPENEM_CD = f8 with protect, constant(2762894.0)

declare ONCE_FREQ_CD = f8 with protect, constant(696531.0)
declare ONCE_SCHED_ID = f8 with protect, constant(24.0)
declare NOW_PRIORITY_CD = f8 with protect, constant(657971.0)
; A NOW or STAT parent becomes Routine so the MAR shows no NOW dose beside
; the Once (code set 4010; prod_check P7 confirms the display key).
declare ROUTINE_PRIORITY_CD = f8 with protect,
  constant(uar_get_code_by("DISPLAYKEY", 4010, "ROUTINE"))
declare MIN_UNIT_CD = f8 with protect, constant(292.0)
; ingredient_type_flag: 1 medication, 2 diluent, 3 additive.
declare MED_TYPE_FLAG = i2 with protect, constant(1)
declare DILUENT_TYPE_FLAG = i2 with protect, constant(2)

declare orderedCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "ORDERED"))
declare completedCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "COMPLETED"))
declare inprocessCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "INPROCESS"))
declare orderActCd = f8 with protect, constant(uar_get_code_by("MEANING", 6003, "ORDER"))
declare modifyActCd = f8 with protect, constant(uar_get_code_by("MEANING", 6003, "MODIFY"))
declare writtenCd = f8 with protect, constant(uar_get_code_by("MEANING", 6006, "WRITTEN"))
declare ordCommentCd = f8 with protect, constant(uar_get_code_by("MEANING", 14, "ORD COMMENT"))
declare authCd = f8 with protect, constant(uar_get_code_by("MEANING", 8, "AUTH"))
declare modResCd = f8 with protect, constant(uar_get_code_by("MEANING", 8, "MODIFIED"))
declare alteredCd = f8 with protect, constant(uar_get_code_by("MEANING", 8, "ALTERED"))

declare rawParam = vc with protect, noconstant("")
declare inputId = f8 with protect, noconstant(0.0)
declare linkId = f8 with protect, noconstant(0.0)
declare triggerId = f8 with protect, noconstant(0.0)
declare actionPrsnlId = f8 with protect, noconstant(0.0)
declare visibleId = f8 with protect, noconstant(0.0)
declare waitTries = i4 with protect, noconstant(0)
declare nowDt = dq8 with protect, noconstant(0.0)
declare resultTxt = vc with protect, noconstant("")
declare sweepTxt = vc with protect, noconstant("")
declare srvMiss = vc with protect, noconstant("")
declare convertRet = i2 with protect, noconstant(0)
declare convertedCnt = i4 with protect, noconstant(0)
declare skippedCnt = i4 with protect, noconstant(0)
declare failedCnt = i4 with protect, noconstant(0)
declare c = i4 with protect, noconstant(0)
declare n = i4 with protect, noconstant(0)
declare stat = i4 with protect, noconstant(0)

declare loadedId = f8 with protect, noconstant(0.0)
declare parentOrderId = f8 with protect, noconstant(0.0)
declare personId = f8 with protect, noconstant(0.0)
declare encntrId = f8 with protect, noconstant(0.0)
declare catalogCd = f8 with protect, noconstant(0.0)
declare catalogTypeCd = f8 with protect, noconstant(0.0)
declare synonymId = f8 with protect, noconstant(0.0)
declare oeFormatId = f8 with protect, noconstant(0.0)
declare medOrderTypeCd = f8 with protect, noconstant(0.0)
declare origOrdAsFlag = i2 with protect, noconstant(0)
declare templateFlag = i2 with protect, noconstant(0)
declare templateOrderId = f8 with protect, noconstant(0.0)
declare orderStatusCd = f8 with protect, noconstant(0.0)
declare activeInd = i2 with protect, noconstant(0)
declare updtCnt = i4 with protect, noconstant(0)
declare lastActionSeq = i4 with protect, noconstant(0)
declare currentStartDt = dq8 with protect, noconstant(0.0)
declare origOrderDt = dq8 with protect, noconstant(0.0)
declare mnemonic = vc with protect, noconstant("")
declare orderedAsMne = vc with protect, noconstant("")
declare hnaMne = vc with protect, noconstant("")
declare drugName = vc with protect, noconstant("")
declare extInfuseHr = f8 with protect, noconstant(0.0)
declare providerId = f8 with protect, noconstant(0.0)
declare commTypeCd = f8 with protect, noconstant(0.0)
declare freqDisp = vc with protect, noconstant("")
declare intervalHr = f8 with protect, noconstant(0.0)
declare intFreqCd = f8 with protect, noconstant(0.0)
declare intFreqDisp = vc with protect, noconstant("")
declare intSchedId = f8 with protect, noconstant(0.0)
declare oldStartDt = dq8 with protect, noconstant(0.0)
declare newStartDt = dq8 with protect, noconstant(0.0)
declare newStopDt = dq8 with protect, noconstant(0.0)
declare convertedById = f8 with protect, noconstant(0.0)
declare preOrderId = f8 with protect, noconstant(0.0)
declare routeTxt = vc with protect, noconstant("")
declare onceRouteTxt = vc with protect, noconstant("")
declare onceOrderId = f8 with protect, noconstant(0.0)
declare priorityTxt = vc with protect, noconstant("")

declare happ = i4 with protect, noconstant(0)
declare htask = i4 with protect, noconstant(0)
declare hstep = i4 with protect, noconstant(0)
declare hreq = i4 with protect, noconstant(0)
declare crmStat = i4 with protect, noconstant(0)
declare replyStatus = vc with protect, noconstant("")
declare replyErr = vc with protect, noconstant("")
declare newOrderId = f8 with protect, noconstant(0.0)

; Parent's current order details (latest value per oe_field_id).
record odtl (
  1 cnt = i4
  1 qual[*]
    2 oe_field_id = f8
    2 oe_field_value = f8
    2 oe_field_display_value = vc
    2 oe_field_dt_tm_value = dq8
    2 oe_field_meaning = vc
    2 oe_field_meaning_id = f8
    2 modified_ind = i2
    2 include_ind = i2
)

; Parent's current ingredients (latest action_sequence).
record ingr (
  1 cnt = i4
  1 action_seq = i4
  1 qual[*]
    2 comp_sequence = i4
    2 catalog_cd = f8
    2 synonym_id = f8
    2 order_mnemonic = vc
    2 ordered_as_mnemonic = vc
    2 hna_order_mnemonic = vc
    2 strength = f8
    2 strength_unit = f8
    2 volume = f8
    2 volume_unit = f8
    2 freetext_dose = vc
    2 freq_cd = f8
    2 ingredient_type_flag = i2
    2 include_in_total_volume_flag = i2
    2 clinically_significant_flag = i2
    2 normalized_rate = f8
    2 normalized_rate_unit_cd = f8
    2 concentration = f8
    2 concentration_unit_cd = f8
)

record cand (
  1 cnt = i4
  1 qual[*]
    2 order_id = f8
)

declare idStr(dId = f8) = vc with protect
subroutine idStr(dId)
  return (trim(cnvtstring(dId, 20, 0), 3))
end

declare fmtDt(dDt = dq8) = vc with protect
subroutine fmtDt(dDt)
  if (dDt > 0)
    return (format(dDt, "mm/dd/yyyy hh:mm;;d"))
  endif
  return ("")
end

declare fmtNum(dVal = f8) = vc with protect
subroutine fmtNum(dVal)
  if (dVal = cnvtint(dVal))
    return (trim(cnvtstring(dVal, 11, 0), 3))
  endif
  return (trim(cnvtstring(dVal, 11, 3), 3))
end

;---------------------------------------------------------------- reads

declare orderVisible(dId = f8) = i2 with protect
subroutine orderVisible(dId)
  declare iHit = i2 with protect, noconstant(0)
  if (dId <= 0.0)
    return (0)
  endif
  select into "nl:"
  from orders o
  plan o
    where o.order_id = dId
  detail
    iHit = 1
  with nocounter
  return (iHit)
end

declare loadOrder(dId = f8) = i2 with protect
subroutine loadOrder(dId)
  declare iHit = i2 with protect, noconstant(0)
  if (dId <= 0.0)
    return (0)
  endif
  select into "nl:"
  from orders o
  plan o
    where o.order_id = dId
  detail
    iHit = 1
    loadedId = o.order_id
    personId = o.person_id
    encntrId = o.encntr_id
    catalogCd = o.catalog_cd
    catalogTypeCd = o.catalog_type_cd
    synonymId = o.synonym_id
    oeFormatId = o.oe_format_id
    medOrderTypeCd = o.med_order_type_cd
    origOrdAsFlag = o.orig_ord_as_flag
    templateFlag = o.template_order_flag
    templateOrderId = o.template_order_id
    orderStatusCd = o.order_status_cd
    activeInd = o.active_ind
    updtCnt = o.updt_cnt
    lastActionSeq = o.last_action_sequence
    currentStartDt = o.current_start_dt_tm
    origOrderDt = o.orig_order_dt_tm
    mnemonic = trim(o.order_mnemonic, 3)
    orderedAsMne = trim(o.ordered_as_mnemonic, 3)
    hnaMne = trim(o.hna_order_mnemonic, 3)
  with nocounter
  if (textlen(orderedAsMne) = 0)
    set orderedAsMne = mnemonic
  endif
  if (textlen(hnaMne) = 0)
    set hnaMne = mnemonic
  endif
  return (iHit)
end

declare resolveDrug(dCatalogCd = f8) = i2 with protect
subroutine resolveDrug(dCatalogCd)
  set drugName = ""
  set extInfuseHr = 0.0
  if (dCatalogCd = CEFEPIME_CD)
    set drugName = "cefepime"
    set extInfuseHr = 4.0
  elseif (dCatalogCd = PIPTZO_CD)
    set drugName = "piperacillin-tazobactam"
    set extInfuseHr = 4.0
  elseif (dCatalogCd = MEROPENEM_CD)
    set drugName = "meropenem"
    set extInfuseHr = 3.0
  else
    return (0)
  endif
  return (1)
end

declare loadAction(dId = f8) = null with protect
subroutine loadAction(dId)
  set providerId = 0.0
  set commTypeCd = 0.0
  select into "nl:"
  from order_action oa
  plan oa
    where oa.order_id = dId
  order by oa.action_sequence
  detail
    if (oa.order_provider_id > 0.0)
      providerId = oa.order_provider_id
    endif
    if (oa.communication_type_cd > 0.0)
      commTypeCd = oa.communication_type_cd
    endif
    if (oa.action_sequence > lastActionSeq)
      lastActionSeq = oa.action_sequence
    endif
  with nocounter
  if (providerId <= 0.0)
    set providerId = actionPrsnlId
  endif
  if (commTypeCd <= 0.0)
    set commTypeCd = writtenCd
  endif
end

declare loadDetails(dId = f8) = null with protect
subroutine loadDetails(dId)
  set odtl->cnt = 0
  set stat = alterlist(odtl->qual, 0)
  select into "nl:"
  from order_detail od
  plan od
    where od.order_id = dId
  order by od.oe_field_id, od.action_sequence desc
  head od.oe_field_id
    odtl->cnt = odtl->cnt + 1
    stat = alterlist(odtl->qual, odtl->cnt)
    odtl->qual[odtl->cnt].oe_field_id = od.oe_field_id
    odtl->qual[odtl->cnt].oe_field_value = od.oe_field_value
    odtl->qual[odtl->cnt].oe_field_display_value = trim(od.oe_field_display_value, 3)
    odtl->qual[odtl->cnt].oe_field_dt_tm_value = od.oe_field_dt_tm_value
    odtl->qual[odtl->cnt].oe_field_meaning = trim(od.oe_field_meaning, 3)
    odtl->qual[odtl->cnt].oe_field_meaning_id = od.oe_field_meaning_id
  with nocounter
end

declare loadIngredients(dId = f8) = null with protect
subroutine loadIngredients(dId)
  set ingr->cnt = 0
  set ingr->action_seq = 0
  set stat = alterlist(ingr->qual, 0)
  select into "nl:"
  from order_ingredient oi
  plan oi
    where oi.order_id = dId
  order by oi.action_sequence desc, oi.comp_sequence
  head report
    ingr->action_seq = oi.action_sequence
  detail
    if (oi.action_sequence = ingr->action_seq)
      ingr->cnt = ingr->cnt + 1
      stat = alterlist(ingr->qual, ingr->cnt)
      ingr->qual[ingr->cnt].comp_sequence = oi.comp_sequence
      ingr->qual[ingr->cnt].catalog_cd = oi.catalog_cd
      ingr->qual[ingr->cnt].synonym_id = oi.synonym_id
      ingr->qual[ingr->cnt].order_mnemonic = trim(oi.order_mnemonic, 3)
      ingr->qual[ingr->cnt].ordered_as_mnemonic = trim(oi.ordered_as_mnemonic, 3)
      ingr->qual[ingr->cnt].hna_order_mnemonic = trim(oi.hna_order_mnemonic, 3)
      ingr->qual[ingr->cnt].strength = oi.strength
      ingr->qual[ingr->cnt].strength_unit = oi.strength_unit
      ingr->qual[ingr->cnt].volume = oi.volume
      ingr->qual[ingr->cnt].volume_unit = oi.volume_unit
      ingr->qual[ingr->cnt].freetext_dose = trim(oi.freetext_dose, 3)
      ingr->qual[ingr->cnt].freq_cd = oi.freq_cd
      ingr->qual[ingr->cnt].ingredient_type_flag = oi.ingredient_type_flag
      ingr->qual[ingr->cnt].include_in_total_volume_flag = oi.include_in_total_volume_flag
      ingr->qual[ingr->cnt].clinically_significant_flag = oi.clinically_significant_flag
      ingr->qual[ingr->cnt].normalized_rate = oi.normalized_rate
      ingr->qual[ingr->cnt].normalized_rate_unit_cd = oi.normalized_rate_unit_cd
      ingr->qual[ingr->cnt].concentration = oi.concentration
      ingr->qual[ingr->cnt].concentration_unit_cd = oi.concentration_unit_cd
    endif
  with nocounter
end

declare parentUpdtCnt(dId = f8) = i4 with protect
subroutine parentUpdtCnt(dId)
  declare iCnt = i4 with protect, noconstant(-1)
  select into "nl:"
  from orders o
  plan o
    where o.order_id = dId
  detail
    iCnt = o.updt_cnt
  with nocounter
  return (iCnt)
end

; New order id from ORDER_SEQ: OAR runs APA only when the request already
; carries the order id.
declare nextOrderId(null) = f8 with protect
subroutine nextOrderId(null)
  declare dNext = f8 with protect, noconstant(0.0)
  select into "nl:"
    x = seq(order_seq, nextval) "#################;rp0"
  from dual
  detail
    dNext = cnvtreal(x)
  with format, nocounter
  return (dNext)
end

;--------------------------------------------------------- detail access

declare locMeaning(sMean = vc) = i4 with protect
subroutine locMeaning(sMean)
  declare iLoc = i4 with protect, noconstant(0)
  return (locateval(iLoc, 1, odtl->cnt, sMean, odtl->qual[iLoc].oe_field_meaning))
end

declare valOf(sMean = vc) = f8 with protect
subroutine valOf(sMean)
  declare iPos = i4 with protect, noconstant(0)
  set iPos = locMeaning(sMean)
  if (iPos > 0)
    return (odtl->qual[iPos].oe_field_value)
  endif
  return (0.0)
end

declare dispOf(sMean = vc) = vc with protect
subroutine dispOf(sMean)
  declare iPos = i4 with protect, noconstant(0)
  set iPos = locMeaning(sMean)
  if (iPos > 0)
    return (odtl->qual[iPos].oe_field_display_value)
  endif
  return ("")
end

declare dtOf(sMean = vc) = dq8 with protect
subroutine dtOf(sMean)
  declare iPos = i4 with protect, noconstant(0)
  set iPos = locMeaning(sMean)
  if (iPos > 0)
    return (odtl->qual[iPos].oe_field_dt_tm_value)
  endif
  return (0.0)
end

declare setMeaning(sMean = vc, dVal = f8, sDisp = vc, dDt = dq8) = i2 with protect
subroutine setMeaning(sMean, dVal, sDisp, dDt)
  declare iPos = i4 with protect, noconstant(0)
  set iPos = locMeaning(sMean)
  if (iPos = 0)
    return (0)
  endif
  set odtl->qual[iPos].oe_field_value = dVal
  set odtl->qual[iPos].oe_field_display_value = sDisp
  set odtl->qual[iPos].oe_field_dt_tm_value = dDt
  set odtl->qual[iPos].modified_ind = 1
  set odtl->qual[iPos].include_ind = 1
  return (1)
end

;------------------------------------------------------------ decisions

; Dosing interval in hours from the FREQ display: BID 12, TID 8, QID 6,
; Daily 24, else the first number. 0 = unreadable or outside 6 to 48 h.
declare parseIntervalHr(sFreq = vc) = f8 with protect
subroutine parseIntervalHr(sFreq)
  declare sF = vc with protect, noconstant("")
  declare sNum = vc with protect, noconstant("")
  declare sCh = vc with protect, noconstant("")
  declare iC = i4 with protect, noconstant(1)
  declare iLen = i4 with protect, noconstant(0)
  declare dHr = f8 with protect, noconstant(0.0)
  set sF = cnvtupper(trim(sFreq, 3))
  set iLen = textlen(sF)
  if (iLen = 0 or findstring("MIN", sF) > 0 or findstring("ONCE", sF) > 0)
    return (0.0)
  endif
  if (findstring("BID", sF) > 0)
    return (12.0)
  endif
  if (findstring("TID", sF) > 0)
    return (8.0)
  endif
  if (findstring("QID", sF) > 0)
    return (6.0)
  endif
  if (findstring("DAILY", sF) > 0 or sF in ("QD", "QDAY", "EVERY DAY"))
    return (24.0)
  endif
  while (iC <= iLen)
    set sCh = substring(iC, 1, sF)
    if (findstring(sCh, "0123456789") > 0)
      set sNum = build2(sNum, sCh)
    elseif (textlen(trim(sNum, 3)) > 0)
      set iC = iLen
    endif
    set iC = iC + 1
  endwhile
  set iC = 1
  while (textlen(trim(sNum, 3)) = 0 and iC <= 6)
    set sCh = piece(sF, " ", iC, "")
    set sCh = replace(replace(replace(sCh, "HRS", "", 0), "HR", "", 0), "H", "", 0)
    set sCh = replace(sCh, "Q", "", 0)
    if (textlen(trim(sCh, 3)) > 0 and isnumeric(trim(sCh, 3)) > 0)
      set sNum = trim(sCh, 3)
    endif
    set iC = iC + 1
  endwhile
  if (textlen(trim(sNum, 3)) = 0)
    return (0.0)
  endif
  set dHr = cnvtreal(trim(sNum, 3))
  if (dHr < 6.0 or dHr > 48.0)
    return (0.0)
  endif
  return (dHr)
end

; every N hr INT frequency code value and FREQUENCY_SCHEDULE id.
declare lookupIntFreq(dHr = f8) = i2 with protect
subroutine lookupIntFreq(dHr)
  set intFreqCd = 0.0
  set intFreqDisp = ""
  set intSchedId = 0.0
  if (dHr = 6.0)
    set intFreqCd = 696553.0
    set intSchedId = 46.0
  elseif (dHr = 8.0)
    set intFreqCd = 696555.0
    set intSchedId = 48.0
  elseif (dHr = 12.0)
    set intFreqCd = 696536.0
    set intSchedId = 29.0
  elseif (dHr = 18.0)
    set intFreqCd = 696538.0
    set intSchedId = 31.0
  elseif (dHr = 24.0)
    set intFreqCd = 696540.0
    set intSchedId = 829229.0
  elseif (dHr = 36.0)
    set intFreqCd = 696542.0
    set intSchedId = 35.0
  elseif (dHr = 48.0)
    set intFreqCd = 696546.0
    set intSchedId = 39.0
  else
    return (0)
  endif
  set intFreqDisp = build2("every ", trim(cnvtstring(dHr, 11, 0), 3), " hr INT")
  return (1)
end

declare hasRecentAdmin(dPersonId = f8) = i2 with protect
subroutine hasRecentAdmin(dPersonId)
  declare iHit = i2 with protect, noconstant(0)
  select into "nl:"
  from clinical_event ce,
    ce_med_result m,
    orders o
  plan ce
    where ce.person_id = dPersonId
      and ce.event_end_dt_tm >= cnvtlookbehind(ADMIN_LOOKBACK)
      and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
      and ce.result_status_cd in (authCd, modResCd, alteredCd)
      and ce.order_id > 0.0
  join m
    where m.event_id = ce.event_id
      and m.admin_dosage > 0
  join o
    where o.order_id = ce.order_id
      and o.orig_ord_as_flag = 0
      and o.catalog_cd = catalogCd
  detail
    iHit = 1
  with nocounter
  return (iHit)
end

; Converted = an order of the same drug on this encounter, ordered at or
; after the parent, carries COMMENT_TXT (the program writes it on the Once
; only; older builds also wrote it on the parent, which this still finds).
; No time window, so SWEEP never re-converts a parent.
declare alreadyConverted(null) = i2 with protect
subroutine alreadyConverted(null)
  declare iHit = i2 with protect, noconstant(0)
  set convertedById = 0.0
  select into "nl:"
  from orders o,
    order_comment ocm,
    long_text lt
  plan o
    where o.encntr_id = encntrId
      and o.orig_order_dt_tm >= cnvtdatetime(origOrderDt)
      and o.catalog_cd = catalogCd
  join ocm
    where ocm.order_id = o.order_id
  join lt
    where lt.long_text_id = ocm.long_text_id
  detail
    if (findstring(COMMENT_TXT, lt.long_text) > 0)
      iHit = 1
      convertedById = o.order_id
    endif
  with nocounter
  return (iHit)
end

; A Once of the same drug already on the encounter (last 4 h) means the
; first dose is already ordered. It counts when it is over 30 min or
; 3 min, when its route is IV push / IV bolus (any or no Infuse Over),
; or when its route is plain IV with no Infuse Over. "IVPB" (piggyback)
; also contains "IVP", so an IVP route display must match exactly.
declare existingLoadDose(null) = i2 with protect
subroutine existingLoadDose(null)
  declare iHit = i2 with protect, noconstant(0)
  declare dInf = f8 with protect, noconstant(0.0)
  declare sUnit = vc with protect, noconstant("")
  declare sFr = vc with protect, noconstant("")
  declare dRoute = f8 with protect, noconstant(0.0)
  declare sRoute = vc with protect, noconstant("")
  select into "nl:"
  from orders o,
    order_detail od
  plan o
    where o.encntr_id = encntrId
      and o.order_id != parentOrderId
      and o.orig_order_dt_tm >= cnvtlookbehind(LOAD_LOOKBACK)
      and o.order_status_cd in (orderedCd, inprocessCd, completedCd)
      and o.orig_ord_as_flag = 0
      and o.catalog_cd = catalogCd
  join od
    where od.order_id = o.order_id
      and od.oe_field_meaning in ("FREQ", "INFUSEOVER", "INFUSEOVERUNIT",
        "RXROUTE")
  order by o.order_id, od.oe_field_meaning, od.action_sequence desc
  head o.order_id
    dInf = 0.0
    sUnit = ""
    sFr = ""
    dRoute = 0.0
    sRoute = ""
  head od.oe_field_meaning
    if (od.oe_field_meaning = "FREQ")
      sFr = cnvtupper(trim(od.oe_field_display_value, 3))
    elseif (od.oe_field_meaning = "INFUSEOVER")
      dInf = od.oe_field_value
    elseif (od.oe_field_meaning = "INFUSEOVERUNIT")
      sUnit = cnvtupper(trim(od.oe_field_display_value, 3))
    else
      dRoute = od.oe_field_value
      sRoute = cnvtupper(trim(od.oe_field_display_value, 3))
    endif
  foot o.order_id
    if (findstring("ONCE", sFr) = 1)
      if (findstring("MIN", sUnit) = 1
        and (dInf = LOAD_INFUSE_MIN or dInf = PUSH_INFUSE_MIN))
        iHit = 1
      elseif (dRoute = IV_BOLUS_ROUTE_CD or findstring("PUSH", sRoute) > 0
        or findstring("BOLUS", sRoute) > 0 or sRoute = "IVP")
        iHit = 1
      elseif (dInf = 0.0 and sRoute = "IV")
        iHit = 1
      endif
    endif
  with nocounter
  return (iHit)
end

;----------------------------------------------------- detail overrides

; OAR refuses a new order unless these auto-verify required details are in
; the request, even blank (oe_field_meaning_id: ParDoses 2067, VolumeDose
; 2058, VolumeUnit 2059, IvSetShellItemId 2098, ReplaceEvery 2068,
; ReplaceEveryUnit 2069, FutureOrder 120, OrderPrice 2082, OrderCost
; 2083, TitrateInd 2078, FreetextRate 2104). The order server does not
; store blank details, so the parent has few of them to copy. Each one on
; the order's format is sent blank unless the Once already sends a value.
declare addRequiredBlanks(null) = null with protect
subroutine addRequiredBlanks(null)
  declare iPos = i4 with protect, noconstant(0)
  declare iL = i4 with protect, noconstant(0)
  select into "nl:"
  from oe_format_fields off,
    order_entry_fields oef,
    oe_field_meaning ofm
  plan off
    where off.oe_format_id = oeFormatId
  join oef
    where oef.oe_field_id = off.oe_field_id
      and oef.oe_field_meaning_id in (2067.0, 2058.0, 2059.0, 2098.0,
        2068.0, 2069.0, 120.0, 2082.0, 2083.0, 2078.0, 2104.0)
  join ofm
    where ofm.oe_field_meaning_id = oef.oe_field_meaning_id
  order by oef.oe_field_id
  head oef.oe_field_id
    iPos = locateval(iL, 1, odtl->cnt, oef.oe_field_id, odtl->qual[iL].oe_field_id)
    if (iPos = 0)
      odtl->cnt = odtl->cnt + 1
      stat = alterlist(odtl->qual, odtl->cnt)
      iPos = odtl->cnt
      odtl->qual[iPos].oe_field_id = oef.oe_field_id
      odtl->qual[iPos].oe_field_meaning = trim(ofm.oe_field_meaning, 3)
      odtl->qual[iPos].oe_field_meaning_id = oef.oe_field_meaning_id
      odtl->qual[iPos].include_ind = 0
    endif
    if (odtl->qual[iPos].include_ind = 0)
      odtl->qual[iPos].oe_field_value = 0.0
      odtl->qual[iPos].oe_field_display_value = ""
      odtl->qual[iPos].oe_field_dt_tm_value = 0
      odtl->qual[iPos].modified_ind = 0
      odtl->qual[iPos].include_ind = 1
    endif
  with nocounter
end

; The 30 min Once: every parent detail except the ones below, then Once /
; 30 min / NOW / start now. IVSETSHELLITEMID, ORDERCOST and ORDERPRICE are
; not copied (APA sets the IV set); addRequiredBlanks re-sends them blank.
declare applyLoadOverrides(null) = i2 with protect
subroutine applyLoadOverrides(null)
  declare dVol = f8 with protect, noconstant(0.0)
  declare dRate = f8 with protect, noconstant(0.0)
  for (n = 1 to odtl->cnt)
    set odtl->qual[n].modified_ind = 1
    set odtl->qual[n].include_ind = 1
    if (odtl->qual[n].oe_field_meaning in ("STOPDTTM", "STOPTYPE",
      "NEXTDOSEDTTM", "DURATION", "DURATIONUNIT", "ADHOCFREQINSTANCE",
      "DIFFINMIN", "ORDERCOST", "ORDERPRICE", "IVSETSHELLITEMID"))
      set odtl->qual[n].include_ind = 0
    endif
  endfor
  if (setMeaning("FREQ", ONCE_FREQ_CD, "Once", 0.0) = 0)
    return (0)
  endif
  call setMeaning("FREQSCHEDID", ONCE_SCHED_ID,
    trim(cnvtstring(ONCE_SCHED_ID, 11, 0), 3), 0.0)
  if (setMeaning("INFUSEOVER", LOAD_INFUSE_MIN,
    trim(cnvtstring(LOAD_INFUSE_MIN, 11, 0), 3), 0.0) = 0)
    return (0)
  endif
  if (setMeaning("INFUSEOVERUNIT", MIN_UNIT_CD, "minutes", 0.0) = 0)
    return (0)
  endif
  set dVol = valOf("TOTALVOLUME")
  if (dVol <= 0.0)
    set dVol = valOf("VOLUMEDOSE")
  endif
  if (dVol > 0.0)
    set dRate = dVol / (LOAD_INFUSE_MIN / 60.0)
    call setMeaning("RATE", dRate, trim(cnvtstring(dRate, 11, 1), 3), 0.0)
  endif
  call setMeaning("RXPRIORITY", NOW_PRIORITY_CD, "NOW", 0.0)
  call setMeaning("REQSTARTDTTM", 0.0, fmtDt(nowDt), nowDt)
  call addRequiredBlanks(null)
  return (1)
end

; The parent modify: first dose one interval from now, stop moved by the
; same amount, INT frequency when the parent had none, and a NOW or STAT
; priority changed to Routine (the Once is the NOW dose).
declare applyDelayOverrides(null) = i2 with protect
subroutine applyDelayOverrides(null)
  declare dStop = dq8 with protect, noconstant(0.0)
  declare sPri = vc with protect, noconstant("")
  for (n = 1 to odtl->cnt)
    set odtl->qual[n].modified_ind = 0
    set odtl->qual[n].include_ind = 1
  endfor
  set priorityTxt = ""
  set sPri = trim(dispOf("RXPRIORITY"), 3)
  if (valOf("RXPRIORITY") = NOW_PRIORITY_CD or cnvtupper(sPri) = "NOW"
    or findstring("STAT", cnvtupper(sPri)) > 0)
    if (textlen(sPri) = 0)
      set sPri = "NOW"
    endif
    if (ROUTINE_PRIORITY_CD > 0.0)
      call setMeaning("RXPRIORITY", ROUTINE_PRIORITY_CD,
        trim(uar_get_code_display(ROUTINE_PRIORITY_CD), 3), 0.0)
      set priorityTxt = build2(" priority ", sPri, " -> ",
        trim(uar_get_code_display(ROUTINE_PRIORITY_CD), 3))
    else
      set priorityTxt = build2(" priority ", sPri, " kept (no ROUTINE code)")
    endif
  endif
  set oldStartDt = dtOf("REQSTARTDTTM")
  if (oldStartDt <= 0)
    set oldStartDt = currentStartDt
  endif
  set newStartDt = datetimeadd(nowDt, intervalHr / 24.0)
  if (setMeaning("REQSTARTDTTM", 0.0, fmtDt(newStartDt), newStartDt) = 0)
    return (0)
  endif
  call setMeaning("NEXTDOSEDTTM", 0.0, fmtDt(newStartDt), newStartDt)
  set newStopDt = 0
  set dStop = dtOf("STOPDTTM")
  if (dStop > 0 and oldStartDt > 0)
    set newStopDt = datetimeadd(dStop, datetimediff(newStartDt, oldStartDt))
    call setMeaning("STOPDTTM", 0.0, fmtDt(newStopDt), newStopDt)
  endif
  if (intFreqCd > 0.0)
    if (setMeaning("FREQ", intFreqCd, intFreqDisp, 0.0) = 0)
      return (0)
    endif
    call setMeaning("FREQSCHEDID", intSchedId,
      trim(cnvtstring(intSchedId, 11, 0), 3), 0.0)
  endif
  return (1)
end

;------------------------------------------------------------ OrderWrite

declare endCrm(null) = null with protect
subroutine endCrm(null)
  if (hstep > 0)
    set stat = uar_CrmEndReq(hstep)
    set hstep = 0
  endif
  if (htask > 0)
    set stat = uar_CrmEndTask(htask)
    set htask = 0
  endif
  if (happ > 0)
    set stat = uar_CrmEndApp(happ)
    set happ = 0
  endif
  set hreq = 0
end

; SRV setters: record the field name in srvMiss when the server refuses it.
declare sD(h = i4, sName = vc, dVal = f8) = null with protect
subroutine sD(h, sName, dVal)
  if (uar_SrvSetDouble(h, nullterm(sName), dVal) = 0)
    set srvMiss = build2(srvMiss, " ", sName)
  endif
end

declare sL(h = i4, sName = vc, iVal = i4) = null with protect
subroutine sL(h, sName, iVal)
  if (uar_SrvSetLong(h, nullterm(sName), iVal) = 0)
    set srvMiss = build2(srvMiss, " ", sName)
  endif
end

declare sS(h = i4, sName = vc, iVal = i2) = null with protect
subroutine sS(h, sName, iVal)
  if (uar_SrvSetShort(h, nullterm(sName), iVal) = 0)
    set srvMiss = build2(srvMiss, " ", sName)
  endif
end

declare sStr(h = i4, sName = vc, sVal = vc) = null with protect
subroutine sStr(h, sName, sVal)
  if (uar_SrvSetString(h, nullterm(sName), nullterm(sVal)) = 0)
    set srvMiss = build2(srvMiss, " ", sName)
  endif
end

declare sDt(h = i4, sName = vc, dDt = dq8) = null with protect
subroutine sDt(h, sName, dDt)
  if (dDt > 0)
    if (uar_SrvSetDate(h, nullterm(sName), cnvtdatetime(dDt)) = 0)
      set srvMiss = build2(srvMiss, " ", sName)
    endif
  endif
end

; Integer field of unknown width: short, else long.
declare sInt(h = i4, sName = vc, iVal = i4) = null with protect
subroutine sInt(h, sName, iVal)
  if (uar_SrvSetShort(h, nullterm(sName), iVal) = 0)
    if (uar_SrvSetLong(h, nullterm(sName), iVal) = 0)
      set srvMiss = build2(srvMiss, " ", sName)
    endif
  endif
end

declare beginOrderWrite(iReq = i4) = i2 with protect
subroutine beginOrderWrite(iReq)
  call endCrm(null)
  set crmStat = uar_CrmBeginApp(APP_ID, happ)
  if (happ = 0)
    set resultTxt = build2("CRM begin app stat=", trim(cnvtstring(crmStat), 3))
    return (0)
  endif
  set crmStat = uar_CrmBeginTask(happ, TASK_ID, htask)
  if (htask = 0)
    set resultTxt = build2("CRM begin task stat=", trim(cnvtstring(crmStat), 3))
    call endCrm(null)
    return (0)
  endif
  set crmStat = uar_CrmBeginReq(htask, "", iReq, hstep)
  if (hstep = 0)
    set resultTxt = build2("CRM begin req ", trim(cnvtstring(iReq), 3),
      " stat=", trim(cnvtstring(crmStat), 3))
    call endCrm(null)
    return (0)
  endif
  set hreq = uar_CrmGetRequest(hstep)
  if (hreq = 0)
    set resultTxt = "CRM get request failed"
    call endCrm(null)
    return (0)
  endif
  return (1)
end

declare addDetails(hOrd = i4) = i2 with protect
subroutine addDetails(hOrd)
  declare iD = i4 with protect, noconstant(0)
  declare hD = i4 with protect, noconstant(0)
  for (iD = 1 to odtl->cnt)
    if (odtl->qual[iD].include_ind = 1)
      set hD = uar_SrvAddItem(hOrd, "detailList")
      if (hD = 0)
        set srvMiss = build2(srvMiss, " detailList")
        return (0)
      endif
      call sD(hD, "oeFieldId", odtl->qual[iD].oe_field_id)
      call sD(hD, "oeFieldValue", odtl->qual[iD].oe_field_value)
      call sStr(hD, "oeFieldDisplayValue", odtl->qual[iD].oe_field_display_value)
      call sDt(hD, "oeFieldDtTmValue", odtl->qual[iD].oe_field_dt_tm_value)
      call sStr(hD, "oeFieldMeaning", odtl->qual[iD].oe_field_meaning)
      call sD(hD, "oeFieldMeaningId", odtl->qual[iD].oe_field_meaning_id)
      call sS(hD, "modifiedInd", odtl->qual[iD].modified_ind)
    endif
  endfor
  return (1)
end

declare addComment(hOrd = i4) = null with protect
subroutine addComment(hOrd)
  declare hC = i4 with protect, noconstant(0)
  set hC = uar_SrvAddItem(hOrd, "commentList")
  if (hC = 0)
    set srvMiss = build2(srvMiss, " commentList")
    return
  endif
  call sD(hC, "commentType", ordCommentCd)
  call sStr(hC, "commentText", COMMENT_TXT)
end

; iNew = 1 (the Once): the drug ingredient(s) only, no diluent, as
;   medication; the primary one (the order's catalog_cd, else the first
;   non-diluent) carries the ORDER-level synonym and mnemonics, or OAR
;   skips APA. APA adds the diluent and IV set.
; iNew = 0 (the parent modify): every current ingredient unchanged, with
;   scPrevIngredientSeq, so OAR keeps the diluent and assigned products.
declare addIngredients(hOrd = i4, iNew = i2) = null with protect
subroutine addIngredients(hOrd, iNew)
  declare iI = i4 with protect, noconstant(0)
  declare hS = i4 with protect, noconstant(0)
  declare iPrim = i4 with protect, noconstant(0)
  if (iNew = 1)
    for (iI = 1 to ingr->cnt)
      if (iPrim = 0 and ingr->qual[iI].catalog_cd = catalogCd)
        set iPrim = iI
      endif
    endfor
    for (iI = 1 to ingr->cnt)
      if (iPrim = 0
        and ingr->qual[iI].ingredient_type_flag != DILUENT_TYPE_FLAG)
        set iPrim = iI
      endif
    endfor
  endif
  for (iI = 1 to ingr->cnt)
    if (iNew = 0 or ingr->qual[iI].ingredient_type_flag != DILUENT_TYPE_FLAG)
      set hS = uar_SrvAddItem(hOrd, "subComponentList")
      if (hS = 0)
        set srvMiss = build2(srvMiss, " subComponentList")
        return
      endif
      if (iI = iPrim)
        call sD(hS, "scCatalogCd", catalogCd)
        call sD(hS, "scSynonymId", synonymId)
        call sStr(hS, "scOrderMnemonic", mnemonic)
        call sStr(hS, "scOrderedAsMnemonic", orderedAsMne)
        call sStr(hS, "scHnaOrderMnemonic", hnaMne)
      else
        call sD(hS, "scCatalogCd", ingr->qual[iI].catalog_cd)
        call sD(hS, "scSynonymId", ingr->qual[iI].synonym_id)
        call sStr(hS, "scOrderMnemonic", ingr->qual[iI].order_mnemonic)
        call sStr(hS, "scOrderedAsMnemonic", ingr->qual[iI].ordered_as_mnemonic)
        call sStr(hS, "scHnaOrderMnemonic", ingr->qual[iI].hna_order_mnemonic)
      endif
      if (ingr->qual[iI].strength > 0.0)
        call sD(hS, "scStrengthDose", ingr->qual[iI].strength)
        call sStr(hS, "scStrengthDoseDisp", fmtNum(ingr->qual[iI].strength))
        call sD(hS, "scStrengthUnit", ingr->qual[iI].strength_unit)
        call sStr(hS, "scStrengthUnitDisp",
          trim(uar_get_code_display(ingr->qual[iI].strength_unit), 3))
      endif
      if (ingr->qual[iI].volume > 0.0)
        call sD(hS, "scVolumeDose", ingr->qual[iI].volume)
        call sStr(hS, "scVolumeDoseDisp", fmtNum(ingr->qual[iI].volume))
        call sD(hS, "scVolumeUnit", ingr->qual[iI].volume_unit)
        call sStr(hS, "scVolumeUnitDisp",
          trim(uar_get_code_display(ingr->qual[iI].volume_unit), 3))
      endif
      if (textlen(ingr->qual[iI].freetext_dose) > 0)
        call sStr(hS, "scFreetextDose", ingr->qual[iI].freetext_dose)
      endif
      if (ingr->qual[iI].freq_cd > 0.0)
        call sD(hS, "scFrequency", ingr->qual[iI].freq_cd)
      endif
      if (iNew = 1)
        call sInt(hS, "scIngredientTypeFlag", MED_TYPE_FLAG)
      else
        call sInt(hS, "scIngredientTypeFlag", ingr->qual[iI].ingredient_type_flag)
        call sInt(hS, "scPrevIngredientSeq", ingr->qual[iI].comp_sequence)
      endif
      call sInt(hS, "scIncludeInTotalVolumeFlag",
        ingr->qual[iI].include_in_total_volume_flag)
      call sInt(hS, "scClinicallySignificantFlag",
        ingr->qual[iI].clinically_significant_flag)
      if (ingr->qual[iI].normalized_rate > 0.0)
        call sD(hS, "scNormalizedRate", ingr->qual[iI].normalized_rate)
        call sD(hS, "scNormalizedRateUnitCd", ingr->qual[iI].normalized_rate_unit_cd)
      endif
      if (ingr->qual[iI].concentration > 0.0)
        call sD(hS, "scConcentration", ingr->qual[iI].concentration)
        call sD(hS, "scConcentrationUnitCd", ingr->qual[iI].concentration_unit_cd)
      endif
      call sInt(hS, "scModifiedFlag", 0)
    endif
  endfor
end

declare readReply(null) = null with protect
subroutine readReply(null)
  declare hRep = i4 with protect, noconstant(0)
  declare hStat = i4 with protect, noconstant(0)
  declare hItem = i4 with protect, noconstant(0)
  set replyStatus = ""
  set replyErr = ""
  set newOrderId = 0.0
  set hRep = uar_CrmGetReply(hstep)
  if (hRep = 0)
    set replyErr = "no reply"
    return
  endif
  set hStat = uar_SrvGetStruct(hRep, "status_data")
  if (hStat > 0)
    set replyStatus = cnvtupper(trim(uar_SrvGetStringPtr(hStat, "status"), 3))
  endif
  set replyErr = trim(uar_SrvGetStringPtr(hRep, "errorStr"), 3)
  set hItem = uar_SrvGetItem(hRep, "orderList", 0)
  if (hItem > 0)
    set newOrderId = uar_SrvGetDouble(hItem, "orderId")
    if (textlen(replyErr) = 0)
      set replyErr = trim(uar_SrvGetStringPtr(hItem, "errorStr"), 3)
    endif
  endif
end

; iNew = 1 places the 30 min Once; iNew = 0 modifies the parent.
; Sent to OAR 560251; falls back to 560201 (no APA) when OAR cannot be
; opened or no order id could be pre-assigned. routeTxt says which.
declare sendOrder(iNew = i2) = i2 with protect
subroutine sendOrder(iNew)
  declare hOrd = i4 with protect, noconstant(0)
  declare iOar = i2 with protect, noconstant(0)
  declare iBeforeCnt = i4 with protect, noconstant(0)
  set iBeforeCnt = updtCnt
  set preOrderId = 0.0
  set routeTxt = "560251"
  if (iNew = 1)
    set preOrderId = nextOrderId(null)
  endif
  if (iNew = 1 and preOrderId <= 0.0)
    set routeTxt = "560201 (no APA: no ORDER_SEQ id)"
  elseif (beginOrderWrite(REQ_OAR) = 1)
    set iOar = 1
  else
    set routeTxt = build2("560201 (no APA: ", resultTxt, ")")
    set preOrderId = 0.0
  endif
  set resultTxt = ""
  if (iOar = 0)
    if (beginOrderWrite(REQ_ORDERWRITE) = 0)
      return (0)
    endif
  endif
  call sD(hreq, "personId", personId)
  call sD(hreq, "encntrId", encntrId)
  call sD(hreq, "actionPersonnelId", actionPrsnlId)
  set hOrd = uar_SrvAddItem(hreq, "orderList")
  if (hOrd = 0)
    set resultTxt = "request has no orderList"
    call endCrm(null)
    return (0)
  endif
  if (iNew = 1)
    if (preOrderId > 0.0)
      call sD(hOrd, "orderId", preOrderId)
    endif
    call sD(hOrd, "actionTypeCd", orderActCd)
    call sDt(hOrd, "currentStartDtTm", nowDt)
  else
    call sD(hOrd, "orderId", parentOrderId)
    call sD(hOrd, "actionTypeCd", modifyActCd)
    call sL(hOrd, "lastUpdtCnt", updtCnt)
    ; Not in every request layout; not recorded in srvMiss when refused.
    set stat = uar_SrvSetLong(hOrd, "lastActionSequence", lastActionSeq)
    call sDt(hOrd, "currentStartDtTm", newStartDt)
  endif
  call sD(hOrd, "catalogCd", catalogCd)
  call sD(hOrd, "catalogTypeCd", catalogTypeCd)
  call sD(hOrd, "synonymId", synonymId)
  call sD(hOrd, "oeFormatId", oeFormatId)
  call sD(hOrd, "medOrderTypeCd", medOrderTypeCd)
  if (iNew = 1)
    call sStr(hOrd, "orderMnemonic", mnemonic)
    call sStr(hOrd, "orderedAsMnemonic", orderedAsMne)
    call sStr(hOrd, "hnaOrderMnemonic", hnaMne)
  endif
  call sS(hOrd, "origOrdAsFlag", 0)
  call sD(hOrd, "orderProviderId", providerId)
  call sD(hOrd, "communicationTypeCd", commTypeCd)
  call sDt(hOrd, "orderDtTm", nowDt)
  if (addDetails(hOrd) = 0)
    set resultTxt = "adding order details failed"
    call endCrm(null)
    return (0)
  endif
  call addIngredients(hOrd, iNew)
  if (iNew = 1)
    call addComment(hOrd)
  endif
  set crmStat = uar_CrmPerform(hstep)
  call readReply(null)
  call endCrm(null)
  if (newOrderId <= 0.0 and preOrderId > 0.0)
    set newOrderId = preOrderId
  endif
  if (crmStat != 0 or replyStatus = "F")
    ; OAR can report a failure after its own 560201 write succeeded. Never
    ; re-send: if the Once is on ORDERS, or the parent's updt_cnt moved,
    ; the write happened.
    if (iOar = 1 and iNew = 1 and orderVisible(preOrderId) = 1)
      set routeTxt = build2("560251 (reply status=", replyStatus, " err=", replyErr,
        " but order written)")
      return (1)
    endif
    if (iOar = 1 and iNew = 0 and parentUpdtCnt(parentOrderId) > iBeforeCnt)
      set routeTxt = build2("560251 (reply status=", replyStatus, " err=", replyErr,
        " but modify written)")
      return (1)
    endif
    return (0)
  endif
  return (1)
end

; " srv_missing=<fields>" when the server refused any field, else "".
declare srvMissTxt(null) = vc with protect
subroutine srvMissTxt(null)
  if (textlen(trim(srvMiss, 3)) = 0)
    return ("")
  endif
  return (build2(" srv_missing=", trim(srvMiss, 3)))
end

;------------------------------------------------------------- convert

; Returns 1 converted, 0 skipped, -1 failed.
declare convertOrder(dId = f8) = i2 with protect
subroutine convertOrder(dId)
  set resultTxt = ""
  set srvMiss = ""
  set onceOrderId = 0.0
  set onceRouteTxt = ""
  set intFreqCd = 0.0
  set intFreqDisp = ""
  set intSchedId = 0.0
  set nowDt = cnvtdatetime(curdate, curtime3)

  if (loadOrder(dId) = 0)
    set resultTxt = build2("failed ORDERS row visible but load failed id=", idStr(dId))
    return (-1)
  endif
  if (templateFlag = 2)
    if (templateOrderId <= 0.0 or loadOrder(templateOrderId) = 0)
      set resultTxt = build2("skip child without readable parent id=", idStr(dId))
      return (0)
    endif
  endif
  set parentOrderId = loadedId

  if (origOrdAsFlag != 0 or encntrId <= 0.0)
    set resultTxt = build2("skip not inpatient parent=", idStr(parentOrderId))
    return (0)
  endif
  if (activeInd != 1 or orderStatusCd != orderedCd)
    set resultTxt = build2("skip status ", trim(uar_get_code_display(orderStatusCd), 3),
      " parent=", idStr(parentOrderId))
    return (0)
  endif
  if (resolveDrug(catalogCd) = 0)
    set resultTxt = build2("skip not extended-infusion drug parent=",
      idStr(parentOrderId))
    return (0)
  endif
  if (origOrderDt < cnvtlookbehind(MAX_ORDER_AGE))
    set resultTxt = build2("skip signed before ", MAX_ORDER_AGE, " parent=",
      idStr(parentOrderId))
    return (0)
  endif
  if (alreadyConverted(null) = 1)
    set resultTxt = build2("skip already converted parent=", idStr(parentOrderId),
      " commented_order=", idStr(convertedById))
    return (0)
  endif

  call loadDetails(parentOrderId)
  if (valOf("INFUSEOVER") != extInfuseHr
    or not (cnvtupper(dispOf("INFUSEOVERUNIT")) in ("HR", "HRS", "HOUR", "HOURS")))
    set resultTxt = build2("skip infuse over ", dispOf("INFUSEOVER"), " ",
      dispOf("INFUSEOVERUNIT"), " expected ",
      trim(cnvtstring(extInfuseHr, 11, 0), 3), " hr ", drugName,
      " parent=", idStr(parentOrderId))
    return (0)
  endif
  if (cnvtupper(dispOf("SCH/PRN")) = "YES")
    set resultTxt = build2("skip PRN parent=", idStr(parentOrderId))
    return (0)
  endif
  set freqDisp = dispOf("FREQ")
  set intervalHr = parseIntervalHr(freqDisp)
  if (intervalHr <= 0.0)
    set resultTxt = build2("skip frequency not read as hours freq=", freqDisp,
      " parent=", idStr(parentOrderId))
    return (0)
  endif
  if (hasRecentAdmin(personId) = 1)
    set resultTxt = build2("skip ", drugName, " given in last 24 h parent=",
      idStr(parentOrderId))
    return (0)
  endif
  if (existingLoadDose(null) = 1)
    set resultTxt = build2("skip Once ", drugName,
      " (30 min, 3 min or IV push) already on encounter parent=",
      idStr(parentOrderId))
    return (0)
  endif
  if (findstring("INT", cnvtupper(trim(freqDisp, 3))) = 0)
    if (lookupIntFreq(intervalHr) = 0)
      set resultTxt = build2("failed no INT frequency for freq=", freqDisp,
        " interval_h=", trim(cnvtstring(intervalHr, 11, 0), 3),
        " parent=", idStr(parentOrderId))
      return (-1)
    endif
  endif

  ; 1. The 30 min Once.
  call loadAction(parentOrderId)
  call loadIngredients(parentOrderId)
  if (applyLoadOverrides(null) = 0)
    set resultTxt = build2("failed parent lacks FREQ or INFUSEOVER details parent=",
      idStr(parentOrderId))
    return (-1)
  endif
  if (sendOrder(1) = 0)
    set resultTxt = build2("failed placing 30 min Once route=", routeTxt,
      " crm=", trim(cnvtstring(crmStat), 3),
      " status=", replyStatus, " err=", replyErr, " ", resultTxt,
      srvMissTxt(null), " parent=", idStr(parentOrderId))
    return (-1)
  endif
  set onceRouteTxt = routeTxt
  set onceOrderId = newOrderId

  ; 2. Delay the parent (reloaded: the Once write may have touched it).
  call loadOrder(parentOrderId)
  call loadDetails(parentOrderId)
  call loadAction(parentOrderId)
  call loadIngredients(parentOrderId)
  if (applyDelayOverrides(null) = 0)
    set resultTxt = build2(
      "failed placed 30 min Once but parent has no REQSTARTDTTM or FREQ parent=",
      idStr(parentOrderId), " once=", idStr(onceOrderId))
    return (-1)
  endif
  if (sendOrder(0) = 0)
    set resultTxt = build2("failed placed 30 min Once but delay failed route=",
      routeTxt, " crm=", trim(cnvtstring(crmStat), 3),
      " status=", replyStatus, " err=", replyErr, " ", resultTxt,
      srvMissTxt(null), " parent=", idStr(parentOrderId),
      " once=", idStr(onceOrderId))
    return (-1)
  endif

  set resultTxt = build2("converted parent=", idStr(parentOrderId),
    " once=", idStr(onceOrderId), " drug=", drugName, " freq=", freqDisp)
  if (intFreqCd > 0.0)
    set resultTxt = build2(resultTxt, " -> ", intFreqDisp)
  endif
  set resultTxt = build2(resultTxt,
    " start ", fmtDt(oldStartDt), " -> ", fmtDt(newStartDt))
  if (newStopDt > 0)
    set resultTxt = build2(resultTxt, " stop -> ", fmtDt(newStopDt))
  endif
  set resultTxt = build2(resultTxt, priorityTxt)
  if (onceRouteTxt != "560251" or routeTxt != "560251")
    set resultTxt = build2(resultTxt, " once_route=", onceRouteTxt,
      " parent_route=", routeTxt)
  endif
  set resultTxt = build2(resultTxt, srvMissTxt(null))
  return (1)
end

declare loadSweepCandidates(null) = null with protect
subroutine loadSweepCandidates(null)
  set cand->cnt = 0
  set stat = alterlist(cand->qual, 0)
  select into "nl:"
  from orders o
  plan o
    where o.orig_order_dt_tm >= cnvtlookbehind(MAX_ORDER_AGE)
      and o.catalog_cd in (CEFEPIME_CD, PIPTZO_CD, MEROPENEM_CD)
      and o.order_status_cd = orderedCd
      and o.template_order_flag in (0, 1)
      and o.orig_ord_as_flag = 0
      and o.active_ind = 1
  order by o.order_id
  head o.order_id
    cand->cnt = cand->cnt + 1
    stat = alterlist(cand->qual, cand->cnt)
    cand->qual[cand->cnt].order_id = o.order_id
  with nocounter
end

;---------------------------------------------------------------- main

set retval = 0
set log_misc1 = ""
set log_message = ""
set rawParam = trim(replace(replace($1, char(34), ""), "'", ""), 3)
set linkId = validate(link_orderid, 0.0)
set triggerId = validate(trigger_orderid, 0.0)
set actionPrsnlId = validate(reqinfo->updt_id, 0.0)

if (cnvtupper(rawParam) = "SWEEP")
  call loadSweepCandidates(null)
  for (c = 1 to cand->cnt)
    set convertRet = convertOrder(cand->qual[c].order_id)
    if (convertRet = 1)
      set convertedCnt = convertedCnt + 1
      set sweepTxt = build2(sweepTxt, " | ", resultTxt)
    elseif (convertRet = -1)
      set failedCnt = failedCnt + 1
      set sweepTxt = build2(sweepTxt, " | ", resultTxt)
    else
      set skippedCnt = skippedCnt + 1
    endif
  endfor
  set resultTxt = build2("SWEEP candidates=", trim(cnvtstring(cand->cnt), 3),
    " converted=", trim(cnvtstring(convertedCnt), 3),
    " skipped=", trim(cnvtstring(skippedCnt), 3),
    " failed=", trim(cnvtstring(failedCnt), 3), sweepTxt)
  if (convertedCnt > 0)
    set retval = 100
  endif
  go to EXIT_SCRIPT
endif

; The triggering order may not be readable yet on ORDER_EVENT: try $1,
; then the linked and trigger order ids, once a second for WAIT_TRIES s.
set inputId = cnvtreal(rawParam)
if (inputId <= 0.0 and linkId <= 0.0 and triggerId <= 0.0)
  set resultTxt = build2("skip no order id param=", rawParam)
  go to EXIT_SCRIPT
endif

set waitTries = 0
while (visibleId <= 0.0 and waitTries <= WAIT_TRIES)
  if (waitTries > 0)
    call pause(1)
  endif
  if (inputId > 0.0 and orderVisible(inputId) = 1)
    set visibleId = inputId
  elseif (linkId > 0.0 and orderVisible(linkId) = 1)
    set visibleId = linkId
  elseif (triggerId > 0.0 and orderVisible(triggerId) = 1)
    set visibleId = triggerId
  endif
  set waitTries = waitTries + 1
endwhile

if (visibleId <= 0.0)
  set resultTxt = build2("deferred to SWEEP: order not readable after ",
    trim(cnvtstring(waitTries - 1), 3), " s param=", rawParam,
    " link=", idStr(linkId), " trigger=", idStr(triggerId))
  go to EXIT_SCRIPT
endif

set convertRet = convertOrder(visibleId)
if (convertRet = 1)
  set retval = 100
  set log_misc1 = idStr(parentOrderId)
endif

#EXIT_SCRIPT
call endCrm(null)
set log_message = build2(resultTxt, " [", BUILD_TAG, "]")
call echo(log_message)

end
go

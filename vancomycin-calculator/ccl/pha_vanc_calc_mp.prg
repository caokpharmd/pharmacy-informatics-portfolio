/*
 * MPage host for the vancomycin AUC calculator.
 * All math and UI live in static JS on the share.
 * Prompt/output follow Understand MPages v58 (OUTDEV + context variables).
 *
 * PrefMaint (Chart level, Discern Report):
 *   REPORT_NAME  = pha_vanc_calc_mp:group1
 *   REPORT_PARAM = "MINE", $PAT_PersonID$, $VIS_EncntrID$
 *   VIEW_CAPTION = Vancomycin AUC Calculator
 *
 * Deployment: copy the static_content folder (css/, js/, js/lib/) to the share
 * and set staticBase.
 *
 * Chart data collected into vc_ctx (JSON, camelCase keys for the JS):
 *   - demographics: birth date (MM/DD/YYYY) and sex (code set 57 CDF meaning)
 *   - weight: latest WEIGHTDOSING on the encounter (contributor 469, PowerChart)
 *   - height: latest height for the person (contributor 469)
 *   - serum creatinine: last 5 results on the encounter
 *   - BUN and WBC (for the note): last 4 results each on the encounter
 *   - vancomycin levels (peak, trough, random): last 5 days, max 30
 *   - vancomycin MAR administrations: last 5 days, max 40
 *   - active (Ordered) inpatient vancomycin orders with dose, frequency, infusion time, route (max 10)
 *   - ld_orders: the 10 newest vancomycin orders in any status except canceled/deleted/voided
 *     (the JS takes the newest Once, non-oral one as the loading dose)
 *   - for the note: active anti-infective orders (Multum category "anti-infectives") with start
 *     date (max 20), and microbiology orders from the last 14 days with organisms (max 20)
 *
 * "Create draft note" (pha_vanc_note.js) sends the active tab's values to
 * pha_vanc_note_save:group1, which saves an in-progress Pharmacy Progress Note ("Vancomycin
 * Note") and returns its event id; the page then opens it with DYNDOC
 * ModifyExistingDocumentByEventId.
*/
drop program pha_vanc_calc_mp:group1 go
create program pha_vanc_calc_mp:group1

prompt
  "Output to File/Printer/MINE" = "MINE"
  , "Person ID" = 0.0
  , "Encounter ID" = 0.0
with OUTDEV, PID, EID

; UNC/drive path with a trailing backslash or a URL with a trailing slash both work.
; The path must be reachable from every PowerChart client.
declare staticBase = vc with constant("I:\Winintel\static_content\custom_mpage_content\pha_vanc_calc\static_content\")
; Appended as ?v= on every css/js URL so IE does not serve stale cached files after a redeploy.
declare appVersion = vc with constant("1.2.11")

; CONFIG: vancomycin pharmacy orderable (discovery query 4).
declare vancCatalogCd = f8 with constant(2770944.00)
; CCL program the "Create draft note" button calls (XMLCclRequest) to save the draft note.
declare noteProgram = vc with constant("PHA_VANC_NOTE_SAVE")
declare hKey1 = vc with constant("HEIGHTLENGTHDOSING")
declare hKey2 = vc with constant("HEIGHTLENGTHMEASURED")
declare hKey3 = vc with constant("HEIGHT")
declare hKey4 = vc with constant("HEIGHTDOSING")
; PowerChart contributor system (code set 89).
declare pcContribCd = f8 with constant(469.0)
; CONFIG: Multum top-level therapeutic category for the note's antibiotic list (1 = anti-infectives).
declare abxCategoryId = f8 with constant(1.0)

; Layout of vc_ctx (the JS reads these as camelCase from cnvtrectojson flag 9):
;   level_type is PEAK, TROUGH or RANDOM.
;   sex is the code set 57 CDF meaning (MALE, FEMALE, ...).
;   Dates are MM/DD/YYYY HH:MM (24 hour), except birth_date which is MM/DD/YYYY.
;   Empty string means not charted. scr[1] and levels[1] are the most recent.
;   admins[*].dose is in dose_unit; orders[*].strength_dose is in strength_unit.
free record vc_ctx
record vc_ctx (
  1 person_id = f8
  1 encntr_id = f8
  1 patient_name = vc
  1 fin = vc
  1 status_msg = vc
  1 note_program = vc
  1 birth_date = vc
  1 sex = vc
  1 height_val = vc
  1 height_units = vc
  1 height_dt = vc
  1 weight_val = vc
  1 weight_units = vc
  1 weight_dt = vc
  1 scr_cnt = i4
  1 scr [*]
    2 result_val = vc
    2 units = vc
    2 dt = vc
    2 normalcy = vc
  1 lab_cnt = i4
  1 labs [*]
    2 lab = vc
    2 result_val = vc
    2 units = vc
    2 dt = vc
    2 normalcy = vc
  1 level_cnt = i4
  1 levels [*]
    2 level_type = vc
    2 event_disp = vc
    2 result_val = vc
    2 units = vc
    2 dt = vc
    2 normalcy = vc
  1 admin_cnt = i4
  1 admins [*]
    2 order_id = f8
    2 start_dt = vc
    2 end_dt = vc
    2 dose = f8
    2 dose_unit = vc
    2 route = vc
  1 ld_order_cnt = i4
  1 ld_orders [*]
    2 order_id = f8
    2 mnemonic = vc
    2 display_line = vc
    2 status = vc
    2 orig_dt = vc
    2 strength_dose = f8
    2 strength_unit = vc
    2 freq = vc
    2 infuse_over = f8
    2 infuse_unit = vc
    2 route = vc
  1 order_cnt = i4
  1 orders [*]
    2 order_id = f8
    2 mnemonic = vc
    2 display_line = vc
    2 orig_dt = vc
    2 strength_dose = f8
    2 strength_unit = vc
    2 freq = vc
    2 infuse_over = f8
    2 infuse_unit = vc
    2 route = vc
  1 abx_cnt = i4
  1 abx [*]
    2 order_id = f8
    2 mnemonic = vc
    2 display_line = vc
    2 start_dt = vc
  1 culture_cnt = i4
  1 cultures [*]
    2 order_id = f8
    2 mnemonic = vc
    2 collected_dt = vc
    2 status = vc
    2 organisms = vc
)

; evc: every resolved event code with its kind (PEAK, TROUGH, RANDOM, SCR, BUN, WBC, WEIGHT, HEIGHT).
free record evc
record evc (
  1 qual [*]
    2 code_value = f8
    2 kind = vc
)

; evg: the same event codes grouped by use, so each clinical_event select can use expand().
;   w = weight, h = height, s = serum creatinine, l = vancomycin levels, o = BUN and WBC.
free record evg
record evg (
  1 w [*]
    2 cd = f8
  1 h [*]
    2 cd = f8
  1 s [*]
    2 cd = f8
  1 l [*]
    2 cd = f8
  1 o [*]
    2 cd = f8
    2 kind = vc
)

; mcat: Multum category ids under abxCategoryId (the category and two levels of subcategories).
free record mcat
record mcat (
  1 qual [*]
    2 cat_id = f8
)

; cul: index of each culture order in vc_ctx->cultures, for the organism select.
free record cul
record cul (
  1 qual [*]
    2 order_id = f8
)

declare personId = f8 with noconstant(cnvtreal($PID))
declare encntrId = f8 with noconstant(cnvtreal($EID))
declare finType = f8 with constant(1077.00)
declare encounterOk = i2 with noconstant(0)
declare jsonOut = vc with noconstant("{}")
declare htmlHead = vc with noconstant("")
declare htmlTail = vc with noconstant("")

; Code values resolved before the selects (no UAR calls inside WHERE clauses).
declare authCd = f8 with constant(uar_get_code_by("MEANING", 8, "AUTH"))
declare modCd = f8 with constant(uar_get_code_by("MEANING", 8, "MODIFIED"))
declare altCd = f8 with constant(uar_get_code_by("MEANING", 8, "ALTERED"))
declare orderedCd = f8 with constant(uar_get_code_by("MEANING", 6004, "ORDERED"))
declare canceledCd = f8 with constant(uar_get_code_by("MEANING", 6004, "CANCELED"))
declare deletedCd = f8 with constant(uar_get_code_by("MEANING", 6004, "DELETED"))
declare voidedCd = f8 with constant(uar_get_code_by("MEANING", 6004, "VOIDEDWRSLT"))
declare stat = i4 with noconstant(0)
declare kindTxt = vc with noconstant("")
declare evcCnt = i4 with noconstant(0)
declare wCnt = i4 with noconstant(0)
declare hCnt = i4 with noconstant(0)
declare sCnt = i4 with noconstant(0)
declare lCnt = i4 with noconstant(0)
declare oCnt = i4 with noconstant(0)
declare labCnt = i4 with noconstant(0)
declare bunCnt = i4 with noconstant(0)
declare wbcCnt = i4 with noconstant(0)
declare labIdx = i4 with noconstant(0)
declare labPos = i4 with noconstant(0)
declare evIdx = i4 with noconstant(0)
declare evLoc = i4 with noconstant(0)
declare evPos = i4 with noconstant(0)
declare wxDone = i2 with noconstant(0)
declare hxDone = i2 with noconstant(0)
declare scrCnt = i4 with noconstant(0)
declare lvlCnt = i4 with noconstant(0)
declare admCnt = i4 with noconstant(0)
declare ordCnt = i4 with noconstant(0)
declare ordIdx = i4 with noconstant(0)
declare ldCnt = i4 with noconstant(0)
declare ldIdx = i4 with noconstant(0)
declare catCnt = i4 with noconstant(0)
declare catFirst = i4 with noconstant(0)
declare catIdx = i4 with noconstant(0)
declare abxCnt = i4 with noconstant(0)
declare culCnt = i4 with noconstant(0)
declare culIdx = i4 with noconstant(0)
declare culPos = i4 with noconstant(0)
declare orgTxt = vc with noconstant("")

set vc_ctx->person_id = personId
set vc_ctx->encntr_id = encntrId
set vc_ctx->note_program = noteProgram

if (encntrId > 0)
  select into "nl:"
  from
    encounter e
    , person p
    , encntr_alias ea
  plan e
    where e.encntr_id = encntrId
    and e.active_ind = 1
    and ((personId = 0.0) or (e.person_id = personId))
  join p
    where p.person_id = e.person_id
    and p.active_ind = 1
  join ea
    where ea.encntr_id = outerjoin(e.encntr_id)
    and ea.encntr_alias_type_cd = outerjoin(finType)
    and ea.active_ind = outerjoin(1)
  detail
    if (encounterOk = 0)
      encounterOk = 1
      personId = e.person_id
      vc_ctx->person_id = e.person_id
      vc_ctx->patient_name = trim(p.name_full_formatted, 3)
      vc_ctx->fin = trim(ea.alias, 3)
      if (p.birth_dt_tm > 0)
        vc_ctx->birth_date = format(p.birth_dt_tm, "MM/DD/YYYY;;D")
      endif
      vc_ctx->sex = trim(uar_get_code_meaning(p.sex_cd), 3)
    endif
  with time = 30, nocounter, maxrec = 1
endif

; Event code lookup (code set 72) by display key.
if (encounterOk = 1)
  select into "nl:"
    cv.code_value
  from
    code_value cv
  plan cv
    where cv.code_set = 72
    and cv.active_ind = 1
    and (cv.display_key in ("CREATININE", "VANCOMYCINPEAK", "VANCOMYCINTROUGH",
      "VANCOMYCINRANDOM", "VANCOMYCINRANDOMLEVEL", "WEIGHTDOSING")
      or cv.display_key in ("BUN", "UREANITROGEN", "BLOODUREANITROGEN")
      or cv.display_key in ("WBC", "WBCCOUNT", "WHITEBLOODCELLCOUNT")
      or cv.display_key in (hKey1, hKey2, hKey3, hKey4))
  detail
    if (cv.display_key = "CREATININE")
      kindTxt = "SCR"
    elseif (cv.display_key in ("BUN", "UREANITROGEN", "BLOODUREANITROGEN"))
      kindTxt = "BUN"
    elseif (cv.display_key in ("WBC", "WBCCOUNT", "WHITEBLOODCELLCOUNT"))
      kindTxt = "WBC"
    elseif (cv.display_key = "VANCOMYCINPEAK")
      kindTxt = "PEAK"
    elseif (cv.display_key = "VANCOMYCINTROUGH")
      kindTxt = "TROUGH"
    elseif (cv.display_key = "VANCOMYCINRANDOM")
      kindTxt = "RANDOM"
    elseif (cv.display_key = "VANCOMYCINRANDOMLEVEL")
      kindTxt = "RANDOM"
    elseif (cv.display_key = "WEIGHTDOSING")
      kindTxt = "WEIGHT"
    else
      kindTxt = "HEIGHT"
    endif
    evcCnt = evcCnt + 1
    stat = alterlist(evc->qual, evcCnt)
    evc->qual[evcCnt].code_value = cv.code_value
    evc->qual[evcCnt].kind = kindTxt
    if (kindTxt = "WEIGHT")
      wCnt = wCnt + 1
      stat = alterlist(evg->w, wCnt)
      evg->w[wCnt].cd = cv.code_value
    elseif (kindTxt = "HEIGHT")
      hCnt = hCnt + 1
      stat = alterlist(evg->h, hCnt)
      evg->h[hCnt].cd = cv.code_value
    elseif (kindTxt = "SCR")
      sCnt = sCnt + 1
      stat = alterlist(evg->s, sCnt)
      evg->s[sCnt].cd = cv.code_value
    elseif (kindTxt in ("BUN", "WBC"))
      oCnt = oCnt + 1
      stat = alterlist(evg->o, oCnt)
      evg->o[oCnt].cd = cv.code_value
      evg->o[oCnt].kind = kindTxt
    else
      lCnt = lCnt + 1
      stat = alterlist(evg->l, lCnt)
      evg->l[lCnt].cd = cv.code_value
    endif
  with time = 30, nocounter
endif

; Weight: most recent on this encounter.
if (wCnt > 0)
  select into "nl:"
    ce.event_end_dt_tm
  from
    clinical_event ce
  plan ce
    where ce.encntr_id = encntrId
    and ce.person_id = personId
    and ce.contributor_system_cd = pcContribCd
    and expand(evIdx, 1, wCnt, ce.event_cd, evg->w[evIdx].cd)
    and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
    and ce.result_status_cd in (authCd, modCd, altCd)
  order by
    ce.event_end_dt_tm desc
  detail
    if (wxDone = 0)
      if (textlen(trim(ce.result_val, 3)) > 0)
        wxDone = 1
        vc_ctx->weight_val = trim(ce.result_val, 3)
        vc_ctx->weight_units = trim(uar_get_code_display(ce.result_units_cd), 3)
        if (ce.event_end_dt_tm > 0)
          vc_ctx->weight_dt = format(ce.event_end_dt_tm, "MM/DD/YYYY HH:MM;;D")
        endif
      endif
    endif
  with time = 30, nocounter
endif

; Height: most recent for the person (any encounter).
if (hCnt > 0)
  select into "nl:"
    ce.event_end_dt_tm
  from
    clinical_event ce
  plan ce
    where ce.person_id = personId
    and ce.contributor_system_cd = pcContribCd
    and expand(evIdx, 1, hCnt, ce.event_cd, evg->h[evIdx].cd)
    and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
    and ce.result_status_cd in (authCd, modCd, altCd)
  order by
    ce.event_end_dt_tm desc
  detail
    if (hxDone = 0)
      if (textlen(trim(ce.result_val, 3)) > 0)
        hxDone = 1
        vc_ctx->height_val = trim(ce.result_val, 3)
        vc_ctx->height_units = trim(uar_get_code_display(ce.result_units_cd), 3)
        if (ce.event_end_dt_tm > 0)
          vc_ctx->height_dt = format(ce.event_end_dt_tm, "MM/DD/YYYY HH:MM;;D")
        endif
      endif
    endif
  with time = 30, nocounter
endif

; Serum creatinine: last 5 results on this encounter (labs: no contributor filter).
if (sCnt > 0)
  select into "nl:"
    ce.event_end_dt_tm
  from
    clinical_event ce
  plan ce
    where ce.encntr_id = encntrId
    and ce.person_id = personId
    and expand(evIdx, 1, sCnt, ce.event_cd, evg->s[evIdx].cd)
    and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
    and ce.result_status_cd in (authCd, modCd, altCd)
  order by
    ce.event_end_dt_tm desc
  detail
    if (scrCnt < 5)
      if (textlen(trim(ce.result_val, 3)) > 0)
        scrCnt = scrCnt + 1
        if (mod(scrCnt, 10) = 1)
          stat = alterlist(vc_ctx->scr, scrCnt + 9)
        endif
        vc_ctx->scr[scrCnt].result_val = trim(ce.result_val, 3)
        vc_ctx->scr[scrCnt].units = trim(uar_get_code_display(ce.result_units_cd), 3)
        if (ce.normalcy_cd > 0.0)
          vc_ctx->scr[scrCnt].normalcy = trim(uar_get_code_display(ce.normalcy_cd), 3)
        endif
        if (ce.event_end_dt_tm > 0)
          vc_ctx->scr[scrCnt].dt = format(ce.event_end_dt_tm, "MM/DD/YYYY HH:MM;;D")
        endif
      endif
    endif
  with time = 30, nocounter
  set stat = alterlist(vc_ctx->scr, scrCnt)
  set vc_ctx->scr_cnt = scrCnt
endif

; BUN and WBC for the note: last 4 results of each on this encounter (labs: no contributor filter).
if (oCnt > 0)
  select into "nl:"
    ce.event_end_dt_tm
  from
    clinical_event ce
  plan ce
    where ce.encntr_id = encntrId
    and ce.person_id = personId
    and expand(evIdx, 1, oCnt, ce.event_cd, evg->o[evIdx].cd)
    and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
    and ce.result_status_cd in (authCd, modCd, altCd)
  order by
    ce.event_end_dt_tm desc
  detail
    labIdx = 0
    labPos = locateval(labIdx, 1, oCnt, ce.event_cd, evg->o[labIdx].cd)
    if (labPos > 0 and textlen(trim(ce.result_val, 3)) > 0)
      kindTxt = evg->o[labPos].kind
      if ((kindTxt = "BUN" and bunCnt < 4) or (kindTxt = "WBC" and wbcCnt < 4))
        if (kindTxt = "BUN")
          bunCnt = bunCnt + 1
        else
          wbcCnt = wbcCnt + 1
        endif
        labCnt = labCnt + 1
        stat = alterlist(vc_ctx->labs, labCnt)
        vc_ctx->labs[labCnt].lab = kindTxt
        vc_ctx->labs[labCnt].result_val = trim(ce.result_val, 3)
        vc_ctx->labs[labCnt].units = trim(uar_get_code_display(ce.result_units_cd), 3)
        if (ce.normalcy_cd > 0.0)
          vc_ctx->labs[labCnt].normalcy = trim(uar_get_code_display(ce.normalcy_cd), 3)
        endif
        if (ce.event_end_dt_tm > 0)
          vc_ctx->labs[labCnt].dt = format(ce.event_end_dt_tm, "MM/DD/YYYY HH:MM;;D")
        endif
      endif
    endif
  with time = 30, nocounter
  set vc_ctx->lab_cnt = labCnt
endif

; Vancomycin levels (peak, trough, random): last 5 days on this encounter, max 30.
if (lCnt > 0)
  select into "nl:"
    ce.event_end_dt_tm
  from
    clinical_event ce
  plan ce
    where ce.encntr_id = encntrId
    and ce.person_id = personId
    and expand(evIdx, 1, lCnt, ce.event_cd, evg->l[evIdx].cd)
    and ce.event_end_dt_tm >= cnvtlookbehind("5,D")
    and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
    and ce.result_status_cd in (authCd, modCd, altCd)
  order by
    ce.event_end_dt_tm desc
  detail
    if (lvlCnt < 30)
      if (textlen(trim(ce.result_val, 3)) > 0)
        lvlCnt = lvlCnt + 1
        if (mod(lvlCnt, 10) = 1)
          stat = alterlist(vc_ctx->levels, lvlCnt + 9)
        endif
        evLoc = 0
        evPos = locateval(evLoc, 1, evcCnt, ce.event_cd, evc->qual[evLoc].code_value)
        if (evPos > 0)
          vc_ctx->levels[lvlCnt].level_type = evc->qual[evPos].kind
        endif
        vc_ctx->levels[lvlCnt].event_disp = trim(uar_get_code_display(ce.event_cd), 3)
        vc_ctx->levels[lvlCnt].result_val = trim(ce.result_val, 3)
        vc_ctx->levels[lvlCnt].units = trim(uar_get_code_display(ce.result_units_cd), 3)
        if (ce.normalcy_cd > 0.0)
          vc_ctx->levels[lvlCnt].normalcy = trim(uar_get_code_display(ce.normalcy_cd), 3)
        endif
        if (ce.event_end_dt_tm > 0)
          vc_ctx->levels[lvlCnt].dt = format(ce.event_end_dt_tm, "MM/DD/YYYY HH:MM;;D")
        endif
      endif
    endif
  with time = 30, nocounter
  set stat = alterlist(vc_ctx->levels, lvlCnt)
  set vc_ctx->level_cnt = lvlCnt
endif

; Vancomycin MAR administrations: last 5 days on this encounter, max 40.
; The MAR child orders carry template_order_id = parent order id, so filter on catalog only.
; An IV set charts each ingredient (vancomycin and the sodium chloride bag) as its own
; clinical event on that order. Keep the vancomycin event only. The bag is dosed in mL
if (encounterOk = 1)
  select into "nl:"
    m.admin_start_dt_tm
  from
    clinical_event ce
    , ce_med_result m
    , orders o
    , code_value ev
  plan ce
    where ce.encntr_id = encntrId
    and ce.person_id = personId
    and ce.event_end_dt_tm >= cnvtlookbehind("5,D")
    and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
    and ce.result_status_cd in (authCd, modCd, altCd)
    and ce.order_id > 0.0
  join m
    where m.event_id = ce.event_id
    and m.admin_dosage > 0
  join o
    where o.order_id = ce.order_id
    and o.catalog_cd = vancCatalogCd
  join ev
    where ev.code_value = ce.event_cd
    and ev.display_key = "*VANCO*"
  order by
    m.admin_start_dt_tm desc
    , ce.event_id
  head ce.event_id
    if (admCnt < 40)
      admCnt = admCnt + 1
      if (mod(admCnt, 10) = 1)
        stat = alterlist(vc_ctx->admins, admCnt + 9)
      endif
      vc_ctx->admins[admCnt].order_id = o.order_id
      if (m.admin_start_dt_tm > 0)
        vc_ctx->admins[admCnt].start_dt = format(m.admin_start_dt_tm, "MM/DD/YYYY HH:MM;;D")
      endif
      if (m.admin_end_dt_tm > 0)
        vc_ctx->admins[admCnt].end_dt = format(m.admin_end_dt_tm, "MM/DD/YYYY HH:MM;;D")
      endif
      vc_ctx->admins[admCnt].dose = m.admin_dosage
      vc_ctx->admins[admCnt].dose_unit = trim(uar_get_code_display(m.dosage_unit_cd), 3)
      vc_ctx->admins[admCnt].route = trim(uar_get_code_display(m.admin_route_cd), 3)
    endif
  with time = 30, nocounter
  set stat = alterlist(vc_ctx->admins, admCnt)
  set vc_ctx->admin_cnt = admCnt
endif

; Loading dose: the 10 newest inpatient vancomycin orders on this encounter in any status
; except canceled, deleted, or voided, with the same order details as the active orders.
; The JS takes the newest one whose frequency is Once and whose route is not oral/enteral,
; whether or not a dose was charted.
if (encounterOk = 1)
  select into "nl:"
    o.order_id
  from
    orders o
    , order_detail od
  plan o
    where o.encntr_id = encntrId
    and o.person_id = personId
    and o.catalog_cd = vancCatalogCd
    and o.order_status_cd != canceledCd
    and o.order_status_cd != deletedCd
    and o.order_status_cd != voidedCd
    and o.template_order_id = 0.0
    and o.orig_ord_as_flag = 0
  join od
    where od.order_id = o.order_id
    and od.oe_field_meaning in ("STRENGTHDOSE", "STRENGTHDOSEUNIT", "FREQ", "INFUSEOVER",
      "INFUSEOVERUNIT", "RXROUTE")
  order by
    o.order_id desc
    , od.oe_field_meaning
    , od.action_sequence desc
  head o.order_id
    ldIdx = 0
    if (ldCnt < 10)
      ldCnt = ldCnt + 1
      ldIdx = ldCnt
      if (mod(ldCnt, 10) = 1)
        stat = alterlist(vc_ctx->ld_orders, ldCnt + 9)
      endif
      vc_ctx->ld_orders[ldIdx].order_id = o.order_id
      vc_ctx->ld_orders[ldIdx].mnemonic = trim(o.order_mnemonic, 3)
      vc_ctx->ld_orders[ldIdx].display_line = trim(o.clinical_display_line, 3)
      vc_ctx->ld_orders[ldIdx].status = trim(uar_get_code_display(o.order_status_cd), 3)
      if (o.orig_order_dt_tm > 0)
        vc_ctx->ld_orders[ldIdx].orig_dt = format(o.orig_order_dt_tm, "MM/DD/YYYY HH:MM;;D")
      endif
    endif
  head od.oe_field_meaning
    if (ldIdx > 0)
      if (od.oe_field_meaning = "STRENGTHDOSE")
        vc_ctx->ld_orders[ldIdx].strength_dose = od.oe_field_value
      elseif (od.oe_field_meaning = "STRENGTHDOSEUNIT")
        vc_ctx->ld_orders[ldIdx].strength_unit = trim(od.oe_field_display_value, 3)
      elseif (od.oe_field_meaning = "FREQ")
        vc_ctx->ld_orders[ldIdx].freq = trim(od.oe_field_display_value, 3)
      elseif (od.oe_field_meaning = "INFUSEOVER")
        vc_ctx->ld_orders[ldIdx].infuse_over = od.oe_field_value
      elseif (od.oe_field_meaning = "INFUSEOVERUNIT")
        vc_ctx->ld_orders[ldIdx].infuse_unit = trim(od.oe_field_display_value, 3)
      elseif (od.oe_field_meaning = "RXROUTE")
        vc_ctx->ld_orders[ldIdx].route = trim(od.oe_field_display_value, 3)
      endif
    endif
  with time = 30, nocounter
  set stat = alterlist(vc_ctx->ld_orders, ldCnt)
  set vc_ctx->ld_order_cnt = ldCnt
endif

; Active (Ordered) inpatient vancomycin orders on this encounter, max 10. orig_ord_as_flag = 0
; keeps inpatient orders and drops prescriptions and documented home medications.
; Each order_detail field can have several rows; the current value is the one with the
; highest action_sequence, which sorts first inside each oe_field_meaning group. Order ids
; increase over time, so order_id desc is newest first.
if (encounterOk = 1)
  select into "nl:"
    o.order_id
  from
    orders o
    , order_detail od
  plan o
    where o.encntr_id = encntrId
    and o.person_id = personId
    and o.catalog_cd = vancCatalogCd
    and o.order_status_cd = orderedCd
    and o.template_order_id = 0.0
    and o.orig_ord_as_flag = 0
  join od
    where od.order_id = o.order_id
    and od.oe_field_meaning in ("STRENGTHDOSE", "STRENGTHDOSEUNIT", "FREQ", "INFUSEOVER",
      "INFUSEOVERUNIT", "RXROUTE")
  order by
    o.order_id desc
    , od.oe_field_meaning
    , od.action_sequence desc
  head o.order_id
    ordIdx = 0
    if (ordCnt < 10)
      ordCnt = ordCnt + 1
      ordIdx = ordCnt
      if (mod(ordCnt, 10) = 1)
        stat = alterlist(vc_ctx->orders, ordCnt + 9)
      endif
      vc_ctx->orders[ordIdx].order_id = o.order_id
      vc_ctx->orders[ordIdx].mnemonic = trim(o.order_mnemonic, 3)
      vc_ctx->orders[ordIdx].display_line = trim(o.clinical_display_line, 3)
      if (o.orig_order_dt_tm > 0)
        vc_ctx->orders[ordIdx].orig_dt = format(o.orig_order_dt_tm, "MM/DD/YYYY HH:MM;;D")
      endif
    endif
  head od.oe_field_meaning
    if (ordIdx > 0)
      if (od.oe_field_meaning = "STRENGTHDOSE")
        vc_ctx->orders[ordIdx].strength_dose = od.oe_field_value
      elseif (od.oe_field_meaning = "STRENGTHDOSEUNIT")
        vc_ctx->orders[ordIdx].strength_unit = trim(od.oe_field_display_value, 3)
      elseif (od.oe_field_meaning = "FREQ")
        vc_ctx->orders[ordIdx].freq = trim(od.oe_field_display_value, 3)
      elseif (od.oe_field_meaning = "INFUSEOVER")
        vc_ctx->orders[ordIdx].infuse_over = od.oe_field_value
      elseif (od.oe_field_meaning = "INFUSEOVERUNIT")
        vc_ctx->orders[ordIdx].infuse_unit = trim(od.oe_field_display_value, 3)
      elseif (od.oe_field_meaning = "RXROUTE")
        vc_ctx->orders[ordIdx].route = trim(od.oe_field_display_value, 3)
      endif
    endif
  with time = 30, nocounter
  set stat = alterlist(vc_ctx->orders, ordCnt)
  set vc_ctx->order_cnt = ordCnt
endif

; ---- Note data: active antibiotics. Multum category abxCategoryId plus two levels of
; subcategories (drugs are filed under the most specific category).
if (encounterOk = 1)
  set catCnt = 1
  set stat = alterlist(mcat->qual, 1)
  set mcat->qual[1].cat_id = abxCategoryId
  select into "nl:"
    x.sub_category_id
  from
    mltm_category_sub_xref x
  plan x
    where x.multum_category_id = abxCategoryId
  detail
    catCnt = catCnt + 1
    stat = alterlist(mcat->qual, catCnt)
    mcat->qual[catCnt].cat_id = x.sub_category_id
  with time = 30, nocounter
  set catFirst = catCnt
  if (catFirst > 1)
    select into "nl:"
      x.sub_category_id
    from
      mltm_category_sub_xref x
    plan x
      where expand(catIdx, 2, catFirst, x.multum_category_id, mcat->qual[catIdx].cat_id)
    detail
      catCnt = catCnt + 1
      stat = alterlist(mcat->qual, catCnt)
      mcat->qual[catCnt].cat_id = x.sub_category_id
    with time = 30, nocounter
  endif

  ; Active (Ordered) inpatient orders whose Multum drug (order_catalog.cki MUL.ORD!dNNNNN)
  ; is in one of those categories. Oldest start first.
  select into "nl:"
    o.order_id
  from
    orders o
    , order_catalog oc
    , mltm_category_drug_xref mx
  plan o
    where o.encntr_id = encntrId
    and o.person_id = personId
    and o.order_status_cd = orderedCd
    and o.template_order_id = 0.0
    and o.orig_ord_as_flag = 0
  join oc
    where oc.catalog_cd = o.catalog_cd
    and oc.cki = "MUL.ORD!*"
  join mx
    where mx.drug_identifier = substring(9, 6, oc.cki)
    and expand(catIdx, 1, catCnt, mx.multum_category_id, mcat->qual[catIdx].cat_id)
  order by
    o.current_start_dt_tm
    , o.order_id
  head o.order_id
    if (abxCnt < 20)
      abxCnt = abxCnt + 1
      if (mod(abxCnt, 10) = 1)
        stat = alterlist(vc_ctx->abx, abxCnt + 9)
      endif
      vc_ctx->abx[abxCnt].order_id = o.order_id
      vc_ctx->abx[abxCnt].mnemonic = trim(o.order_mnemonic, 3)
      vc_ctx->abx[abxCnt].display_line = trim(o.clinical_display_line, 3)
      if (o.current_start_dt_tm > 0)
        vc_ctx->abx[abxCnt].start_dt = format(o.current_start_dt_tm, "MM/DD/YYYY HH:MM;;D")
      elseif (o.orig_order_dt_tm > 0)
        vc_ctx->abx[abxCnt].start_dt = format(o.orig_order_dt_tm, "MM/DD/YYYY HH:MM;;D")
      endif
    endif
  with time = 30, nocounter
  set stat = alterlist(vc_ctx->abx, abxCnt)
  set vc_ctx->abx_cnt = abxCnt
endif

; ---- Note data: cultures. Microbiology orders (activity type display key MICRO*) from the
; last 14 days on this encounter, newest first, then their organisms (CE_MICROBIOLOGY).
if (encounterOk = 1)
  select into "nl:"
    o.order_id
  from
    orders o
    , code_value act
  plan o
    where o.encntr_id = encntrId
    and o.person_id = personId
    and o.template_order_id = 0.0
    and o.orig_order_dt_tm >= cnvtlookbehind("14,D")
  join act
    where act.code_value = o.activity_type_cd
    and act.display_key = "MICRO*"
  order by
    o.orig_order_dt_tm desc
    , o.order_id
  head o.order_id
    if (culCnt < 20)
      culCnt = culCnt + 1
      if (mod(culCnt, 10) = 1)
        stat = alterlist(vc_ctx->cultures, culCnt + 9)
        stat = alterlist(cul->qual, culCnt + 9)
      endif
      cul->qual[culCnt].order_id = o.order_id
      vc_ctx->cultures[culCnt].order_id = o.order_id
      vc_ctx->cultures[culCnt].mnemonic = trim(o.order_mnemonic, 3)
      vc_ctx->cultures[culCnt].status = trim(uar_get_code_display(o.order_status_cd), 3)
      if (o.current_start_dt_tm > 0)
        vc_ctx->cultures[culCnt].collected_dt = format(o.current_start_dt_tm, "MM/DD/YYYY HH:MM;;D")
      endif
    endif
  with time = 30, nocounter
  set stat = alterlist(vc_ctx->cultures, culCnt)
  set stat = alterlist(cul->qual, culCnt)
  set vc_ctx->culture_cnt = culCnt
endif

if (culCnt > 0)
  select into "nl:"
    ce.order_id
  from
    clinical_event ce
    , ce_microbiology cm
  plan ce
    where ce.person_id = personId
    and expand(culIdx, 1, culCnt, ce.order_id, cul->qual[culIdx].order_id)
    and ce.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
  join cm
    where cm.event_id = ce.event_id
    and cm.organism_cd > 0.0
    and cm.valid_until_dt_tm > cnvtdatetime(curdate, curtime3)
  order by
    ce.order_id
    , cm.organism_cd
  head ce.order_id
    culPos = locateval(culIdx, 1, culCnt, ce.order_id, cul->qual[culIdx].order_id)
  head cm.organism_cd
    if (culPos > 0)
      ; Code set 1021: the description holds the full organism name (display is "SA").
      orgTxt = trim(uar_get_code_description(cm.organism_cd), 3)
      if (textlen(orgTxt) = 0)
        orgTxt = trim(uar_get_code_display(cm.organism_cd), 3)
      endif
      if (textlen(vc_ctx->cultures[culPos].organisms) = 0)
        vc_ctx->cultures[culPos].organisms = orgTxt
      elseif (findstring(orgTxt, vc_ctx->cultures[culPos].organisms) = 0)
        vc_ctx->cultures[culPos].organisms = build2(vc_ctx->cultures[culPos].organisms, "; ", orgTxt)
      endif
    endif
  with time = 30, nocounter
endif

if (encntrId <= 0.0)
  set vc_ctx->status_msg = concat(
    "No encounter id was passed to the view. PrefMaint REPORT_PARAM must pass ",
    "MINE, the chart person id, and the visit encounter id, ",
    "and the chart must have a selected visit.")
elseif (encounterOk = 0)
  set vc_ctx->status_msg = "No active encounter was found for this visit."
endif

; Flag 9 matches the EKS alert style (pretty JSON, no record-name root).
set jsonOut = cnvtrectojson(vc_ctx, 9, 1)

; The JSON is printed on one row and must stay under maxcol (32000). The list caps (5 SCr,
; 30 levels, 40 administrations, 10 orders) normally keep it well below that. Safety net:
; if it is still too big, drop the oldest cultures, the newest antibiotics (the list is
; oldest first), the oldest administrations, then the oldest levels.
while ((textlen(jsonOut) > 31000) and (vc_ctx->culture_cnt > 5))
  set vc_ctx->culture_cnt = vc_ctx->culture_cnt - 1
  set stat = alterlist(vc_ctx->cultures, vc_ctx->culture_cnt)
  set jsonOut = cnvtrectojson(vc_ctx, 9, 1)
endwhile
while ((textlen(jsonOut) > 31000) and (vc_ctx->abx_cnt > 5))
  set vc_ctx->abx_cnt = vc_ctx->abx_cnt - 1
  set stat = alterlist(vc_ctx->abx, vc_ctx->abx_cnt)
  set jsonOut = cnvtrectojson(vc_ctx, 9, 1)
endwhile
while ((textlen(jsonOut) > 31000) and (vc_ctx->admin_cnt > 10))
  set vc_ctx->admin_cnt = vc_ctx->admin_cnt - 1
  set stat = alterlist(vc_ctx->admins, vc_ctx->admin_cnt)
  set jsonOut = cnvtrectojson(vc_ctx, 9, 1)
endwhile
while ((textlen(jsonOut) > 31000) and (vc_ctx->level_cnt > 10))
  set vc_ctx->level_cnt = vc_ctx->level_cnt - 1
  set stat = alterlist(vc_ctx->levels, vc_ctx->level_cnt)
  set jsonOut = cnvtrectojson(vc_ctx, 9, 1)
endwhile

set htmlHead = buildPageHead(null)
set htmlTail = buildPageTail(null)

; Three rows, each under maxcol = 32000: page head, JSON, page tail.
select into $outdev
from
  dummyt d
plan d
detail
  col 0
  call print(htmlHead)
  row +1
  col 0
  call print(jsonOut)
  row +1
  col 0
  call print(htmlTail)
with nocounter, noheading, format = variable, maxcol = 32000, maxrow = 10

subroutine (buildPageHead(null)=vc)
  return(build2(
    ^<!DOCTYPE html>^,
    ^<html><head>^,
    ^<meta http-equiv="Content-Type" content="text/html; charset=utf-8"/>^,
    ^<meta http-equiv="x-ua-compatible" content="IE=10"/>^,
    ^<meta name="discern" content="XMLCCLREQUEST,MPAGES_EVENT"/>^,
    ^<title>Vancomycin AUC Calculator</title>^,
    ^<link rel="stylesheet" type="text/css" href="^,
    staticBase,
    ^css/pha_vanc_calc.css?v=^,
    appVersion,
    ^"/>^,
    ^</head><body>^,
    ^<div id="vancApp"></div>^,
    ^<script type="text/javascript" src="^,
    staticBase,
    ^js/lib/jquery-1.12.4.min.js?v=^,
    appVersion,
    ^"></script>^,
    ^<script type="text/javascript" src="^,
    staticBase,
    ^js/lib/jquery.flot.min.js?v=^,
    appVersion,
    ^"></script>^,
    ^<script type="text/javascript" src="^,
    staticBase,
    ^js/pha_vanc_pk.js?v=^,
    appVersion,
    ^"></script>^,
    ^<script type="text/javascript" src="^,
    staticBase,
    ^js/pha_vanc_chart.js?v=^,
    appVersion,
    ^"></script>^,
    ^<script type="text/javascript" src="^,
    staticBase,
    ^js/pha_vanc_note.js?v=^,
    appVersion,
    ^"></script>^,
    ^<script type="text/javascript" src="^,
    staticBase,
    ^js/pha_vanc_ui.js?v=^,
    appVersion,
    ^"></script>^,
    ^<script>var VANC_CONTEXT = ^
  ))
end

subroutine (buildPageTail(null)=vc)
  return(build2(
    ^;</script>^,
    ^<script>^,
    ^if(typeof VANC_CONTEXT==="undefined"||VANC_CONTEXT==null){VANC_CONTEXT={};}^,
    ^if(typeof PhaVancUI==="undefined"){^,
    ^document.getElementById("vancApp").innerHTML=^,
    ^"<div style='padding:12px;color:red;font-family:Arial'>^,
    ^The calculator scripts did not load. ^,
    ^Check staticBase in pha_vanc_calc_mp.prg ^,
    ^and that the share is reachable.</div>";^,
    ^}else{PhaVancUI.init(VANC_CONTEXT);}^,
    ^</script></body></html>^
  ))
end

end
go

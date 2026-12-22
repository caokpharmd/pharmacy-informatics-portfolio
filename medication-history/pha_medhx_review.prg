/*
 * PHA_MEDHX_REVIEW logic: does this provider have an unreviewed medication history change?
 *
 * EKM: EKS_EXEC_CCL_L  pha_medhx_review:group1
 *      Parameter 1 = @ENCOUNTERID:{Patient}   (no quotes, same as pha_med_hist)
 *      Alias the template  medHx   (the HTML reads it as the MISC token for medHx)
 * Evoke OPENCHART. Current user = reqinfo->updt_id.
 *
 * retval 100 (show the alert) when all of these hold:
 *   - no discharge reconciliation (ORDER_RECON.recon_type_flag 3) on the encounter
 *   - the encounter has a medication history (ORM_ORD_HIST_SNAPSHOT)
 *   - the newest history was performed neither by the provider nor by anyone whose position
 *     display begins with "Physician" (a physician's history counts as already known)
 *   - the newest history differs from the provider's baseline (added, removed, or
 *     changed dose / route / frequency / PRN). The baseline is the newest by date of:
 *       ACK   the newest snapshot that ANY user acknowledged with this rule on the encounter
 *             (EKS_DLG_EVENT, ACTION_FLAG 3, LONG_TEXT "MEDHX ACK SNAP=<snapshot id>"). One
 *             physician's review counts for every physician.
 *       OWN   the newest snapshot the provider performed
 *       PHYS  the newest snapshot performed by a "Physician..." position
 *     When PHYS wins and there is no ACK, a newer admission reconciliation wins over it.
 *     With none of the three:
 *       RECON the home meds addressed in admission reconciliation (recon_type_flag 1)
 *       NONE  nothing: every current home med is listed
 *   Changes up to a physician's history are never shown: they are in the PHYS baseline.
 *   Prescriptions are compared only when written 24 hours or more before admission
 *   (ORDERS.orig_order_dt_tm <= ENCOUNTER.reg_dt_tm - 24 h): such a prescription is a home med
 *   the patient brought in. Any other prescription (history components with the Prescriptions
 *   venue, reconciled orders with orig_ord_as_flag 1) is left out, as are reconciled orders
 *   that the newest history left out. TNF (template non-formulary) placeholder orders are
 *   never compared (TNF_KEYS).
 *
 * Comparison (build 2026-11-25b): medication mnemonic, then a key per row of dose | route |
 * frequency | PRN. Dose and PRN come from the clinical display line (1 g = 1000 mg). Route and
 * frequency come from the order's own codes at the history row's action (ORDER_DETAIL FREQ /
 * RXROUTE): two frequencies are the same when FREQUENCY_SCHEDULE gives the same doses per week
 * (Daily = every 24 hr INT; BID is not). The program sends each row's key to the page
 * (sig_key), so the page shows exactly what fired. A wording-only change does not fire.
 *
 * log_misc1 = cnvtrectojson(mx): both lists, flat (base_orders[*], new_orders[*]).
 */
drop program pha_medhx_review:group1 go
create program pha_medhx_review:group1


declare BUILD_TAG = vc with constant("[build 2026-11-25b]")
declare ACK_MARK = vc with constant("MEDHX ACK SNAP=")
declare FIN_TYPE = f8 with constant(1077.00)

/* Dose lookup tables (from the pha_med_hist_mp page script: MASSU, UNITU, FORMU), written as
   "|KEY=VALUE|" for mapGet(). Frequency and route are compared by code (build 2026-11-25b). */
declare MASS_U = vc with noconstant(" ")
declare UNIT_U = vc with noconstant(" ")
declare FORM_U = vc with noconstant(" ")
set MASS_U = concat("|MG=1|MILLIGRAM=1|MILLIGRAMS=1|G=1000|GM=1000|GRAM=1000|GRAMS=1000",
  "|MCG=0.001|MICROGRAM=0.001|MICROGRAMS=0.001|")
set UNIT_U = "|UNIT|UNITS|IU|INTLUNIT|INTLUNITS|"
set FORM_U = concat("|TAB=TAB|TABS=TAB|TABLET=TAB|TABLETS=TAB|CAP=CAP|CAPS=CAP|CAPSULE=CAP|CAPSULES=CAP",
  "|PACKET=PACKET|PACKETS=PACKET|ML=ML|PUFF=PUFF|PUFFS=PUFF|DROP=DROP|DROPS=DROP|SPRAY=SPRAY|SPRAYS=SPRAY",
  "|PATCH=PATCH|PATCHES=PATCH|APPLICATION=APPL|APPLICATIONS=APPL|SUPP=SUPP|SUPPOSITORY=SUPP|EA=EA|EACH=EA",
  "|VIAL=VIAL|SYRINGE=SYRINGE|PEN=PEN|INHALATION=INH|INHALATIONS=INH|LOZENGE=LOZENGE|TROCHE=TROCHE",
  "|CAPFUL=CAPFUL|SCOOP=SCOOP|TSP=TSP|TBSP=TBSP|")
/* TNF (template non-formulary) placeholder orderables, by code set 200 DISPLAY_KEY, written
   "|KEY|KEY|" (discovery T1, 11/17/2026: TNF (continuous) 19664706, TNF (intermittent) 19664703,
   TNF (medication) 274145175; plus Patient's Own Med 2556243201, Rx mnemonic TNFPOM, per the
   user 11/17/2026). A key that doesn't resolve skips nothing; the audit shows
   tnfCats=<keys found>, 4 when all resolve. */
declare TNF_KEYS = vc with constant("|TNFCONTINUOUS|TNFINTERMITTENT|TNFMEDICATION|PATIENTSOWNMED|")
/* Frequencies (code set 4003) in use with no usable FREQUENCY_SCHEDULE row (discovery FR2 / FR4,
   11/25/2026), compared as the frequency after "=": Bedtime, After Lunch, After Dinner and
   Daily - AM Fasting as Daily (696530); Three times per day (0700-1100-1500) as TID (696529);
   ONCE Unsched as Once (696531); As Directed (Routine) as As Directed (4199451). */
declare FREQ_SAME = vc with constant(concat("|2719009159=696530|2626027777=696530|2626027791=696530",
  "|3082136125=696530|2964594777=696529|2629109229=696531|2928506559=4199451|"))
/* Routes (code set 4001) that mean the same: Chewed (673847) as Oral (318185) */
declare ROUTE_SAME = vc with constant("|673847=318185|")


free record mx
record mx (
  1 build = vc
  1 mode = vc
  1 person_id = vc
  1 encntr_id = vc
  1 patient_name = vc
  1 fin = vc
  1 new_snap_id = vc
  1 new_hist_date = vc
  1 new_performed_by = vc
  1 new_performed_position = vc
  1 base_desc = vc
  1 added_cnt = i4
  1 changed_cnt = i4
  1 removed_cnt = i4
  1 base_count = i4
  1 base_orders [*]
    2 order_id = f8
    2 snapshot_med = vc
    2 clinical_line = vc
    2 venue_type = vc
    2 compliance_status = vc
    2 order_last_upd = vc
    2 action_seq = i4
    2 freq_cd = f8
    2 route_cd = f8
    2 sig_key = vc
  1 new_count = i4
  1 new_orders [*]
    2 order_id = f8
    2 snapshot_med = vc
    2 clinical_line = vc
    2 venue_type = vc
    2 compliance_status = vc
    2 order_last_upd = vc
    2 action_seq = i4
    2 freq_cd = f8
    2 route_cd = f8
    2 sig_key = vc
)


free record wk
record wk (
  1 bse [*]
    2 med = vc
    2 sig = vc
  1 nwl [*]
    2 med = vc
    2 sig = vc
  1 skip [*]
    2 order_id = f8
  1 ack [*]
    2 snap_id = f8
    2 prsnl_id = f8
    2 desc = vc
  1 cod [*]
    2 order_id = f8
    2 seq = i4
    2 freq_cd = f8
    2 route_cd = f8
    2 freq_set = i2
    2 route_set = i2
  1 fq [*]
    2 cd = f8
    2 key = vc
    2 done = i2
)


declare encntrId = f8 with noconstant($1)
declare personId = f8 with noconstant(0.0)
declare userId = f8 with noconstant(0.0)
declare goOn = i2 with noconstant(1)
declare fire = i2 with noconstant(0)
declare outcome = vc with noconstant("start")
declare dischRecon = i2 with noconstant(0)
declare reconId = f8 with noconstant(0.0)
declare reconDesc = vc with noconstant(" ")
declare snapRows = i4 with noconstant(0)
declare newSnapId = f8 with noconstant(0.0)
declare newSnapBy = f8 with noconstant(0.0)
declare ownSnapId = f8 with noconstant(0.0)
declare ownSnapDtTm = dq8 with noconstant(0.0)
declare ownSnapDesc = vc with noconstant(" ")
declare physSnapId = f8 with noconstant(0.0)
declare physSnapDtTm = dq8 with noconstant(0.0)
declare physSnapDesc = vc with noconstant(" ")
declare newSnapPhys = i2 with noconstant(0)
declare posDisp = vc with noconstant(" ")
declare reconDtTm = dq8 with noconstant(0.0)
declare baseDtTm = dq8 with noconstant(0.0)
declare ackSnapId = f8 with noconstant(0.0)
declare ackSnapDtTm = dq8 with noconstant(0.0)
declare ackDesc = vc with noconstant(" ")
declare ackRows = i4 with noconstant(0)
declare ackCnt = i4 with noconstant(0)
declare ackPos = i4 with noconstant(0)
declare ackOne = f8 with noconstant(0.0)
declare ackBy = f8 with noconstant(0.0)
declare k = i4 with noconstant(0)
declare markPos = i4 with noconstant(0)
declare baseSnapId = f8 with noconstant(0.0)
declare loadSnapId = f8 with noconstant(0.0)
declare loadToBase = i2 with noconstant(0)
declare i = i4 with noconstant(0)
declare j = i4 with noconstant(0)
declare medFound = i2 with noconstant(0)
declare sigFound = i2 with noconstant(0)
declare reconNamed = i4 with noconstant(0)
declare skipCnt = i4 with noconstant(0)
declare skipRow = i2 with noconstant(0)
declare skipHit = i2 with noconstant(0)
declare keptCnt = i4 with noconstant(0)
declare rxSkipped = i4 with noconstant(0)
declare tnfSkipped = i4 with noconstant(0)
declare reconDropped = i4 with noconstant(0)
declare tnfCodes = vc with noconstant("|")
declare tnfCats = i4 with noconstant(0)
declare tnfKey = vc with noconstant(" ")
declare tnfCd = f8 with noconstant(0.0)
declare tnfPos = i4 with noconstant(2)
declare regDtTm = dq8 with noconstant(0.0)
declare rxCutoff = dq8 with noconstant(0.0)
declare rxIncluded = i4 with noconstant(0)
declare reconRxSkipped = i4 with noconstant(0)
declare codN = i4 with noconstant(0)
declare codPos = i4 with noconstant(0)
declare k2 = i4 with noconstant(0)
declare fqN = i4 with noconstant(0)
declare fqPos = i4 with noconstant(0)
declare fqWeek = f8 with noconstant(0.0)
declare fqSched = i4 with noconstant(0)
declare freqCoded = i4 with noconstant(0)
declare routeCoded = i4 with noconstant(0)
declare rowCnt = i4 with noconstant(0)


set retval = 0
set mx->build = BUILD_TAG

/* TNF catalog codes as "|code|code|" */
set tnfKey = piece(TNF_KEYS, "|", tnfPos, "~END~")
while (tnfKey != "~END~")
  if (textlen(trim(tnfKey, 3)) > 0)
    set tnfCd = uar_get_code_by("DISPLAYKEY", 200, nullterm(trim(tnfKey, 3)))
    if (tnfCd > 0.0)
      set tnfCodes = concat(tnfCodes, idTxt(tnfCd), "|")
      set tnfCats = tnfCats + 1
    endif
  endif
  set tnfPos = tnfPos + 1
  set tnfKey = piece(TNF_KEYS, "|", tnfPos, "~END~")
endwhile

if (encntrId <= 0.0)
  set encntrId = validate(trigger_encntrid, 0.0)
endif
set userId = validate(reqinfo->updt_id, 0.0)

if (encntrId <= 0.0)
  set goOn = 0
  set outcome = "NO ALERT: no encntr_id"
elseif (userId <= 0.0)
  set goOn = 0
  set outcome = "NO ALERT: no reqinfo->updt_id"
endif


/* Patient name, FIN, person_id */
if (goOn = 1)
  select into "nl:"
  from
    encounter e
    , person p
    , encntr_alias ea
  plan e
    where e.encntr_id = encntrId
  join p
    where p.person_id = e.person_id
  join ea
    where ea.encntr_id = outerjoin(e.encntr_id)
    and ea.encntr_alias_type_cd = outerjoin(FIN_TYPE)
    and ea.active_ind = outerjoin(1)
  detail
    if (personId = 0.0)
      personId = e.person_id
      mx->patient_name = trim(p.name_full_formatted, 3)
      mx->fin = trim(ea.alias, 3)
      regDtTm = e.reg_dt_tm
    endif
  with nocounter, time = 30
  if (personId = 0.0)
    set goOn = 0
    set outcome = "NO ALERT: encounter not found"
  endif
  /* Prescriptions written at or before this time are compared (Admit DT = REG_DT_TM, less
     24 hours). No registration date: no prescription is compared. */
  if (regDtTm > 0.0)
    set rxCutoff = datetimeadd(regDtTm, -1)
  endif
endif


/* Reconciliation headers: any discharge recon stops the rule; newest admission recon is kept */
if (goOn = 1)
  select into "nl:"
    stat_disp = uar_get_code_display(orc.recon_status_cd)
  from
    order_recon orc
    , prsnl pr
  plan orc
    where orc.encntr_id = encntrId
  join pr
    where pr.person_id = outerjoin(orc.performed_prsnl_id)
  order by
    orc.performed_dt_tm desc
    , orc.order_recon_id desc
  detail
    if (orc.recon_type_flag = 3)
      dischRecon = 1
    endif
    if (orc.recon_type_flag = 1)
      if (reconId = 0.0)
        reconId = orc.order_recon_id
        reconDtTm = orc.performed_dt_tm
        reconDesc = build2("admission medication reconciliation (", trim(stat_disp, 3), ") by ",
          trim(pr.name_full_formatted, 3), " on ", format(orc.performed_dt_tm, "MM/DD/YYYY HH:MM;;D"))
      endif
    endif
  with nocounter, time = 30
  if (dischRecon = 1)
    set goOn = 0
    set outcome = "NO ALERT: discharge reconciliation exists"
  endif
endif


/* Medication history snapshots: newest overall, newest performed by this user, and newest
   performed by a position whose display begins with "Physician" (current PRSNL.position_cd) */
if (goOn = 1)
  select into "nl:"
  from
    orm_ord_hist_snapshot oohs
    , prsnl pr
  plan oohs
    where oohs.encntr_id = encntrId
  join pr
    where pr.person_id = outerjoin(oohs.performed_person_id)
  order by
    oohs.performed_dt_tm desc
    , oohs.orm_ord_hist_snapshot_id desc
  detail
    snapRows = snapRows + 1
    posDisp = trim(uar_get_code_display(pr.position_cd), 3)
    if (newSnapId = 0.0)
      newSnapId = oohs.orm_ord_hist_snapshot_id
      newSnapBy = oohs.performed_person_id
      mx->new_hist_date = format(oohs.performed_dt_tm, "MM/DD/YYYY HH:MM;;D")
      mx->new_performed_by = trim(pr.name_full_formatted, 3)
      mx->new_performed_position = posDisp
      if (cnvtupper(substring(1, 9, posDisp)) = "PHYSICIAN")
        newSnapPhys = 1
      endif
    endif
    if (physSnapId = 0.0)
      if (cnvtupper(substring(1, 9, posDisp)) = "PHYSICIAN")
        physSnapId = oohs.orm_ord_hist_snapshot_id
        physSnapDtTm = oohs.performed_dt_tm
        physSnapDesc = build2("medication history by ", trim(pr.name_full_formatted, 3), " (", posDisp,
          ") on ", format(oohs.performed_dt_tm, "MM/DD/YYYY HH:MM;;D"))
      endif
    endif
    if (ownSnapId = 0.0)
      if (oohs.performed_person_id = userId)
        ownSnapId = oohs.orm_ord_hist_snapshot_id
        ownSnapDtTm = oohs.performed_dt_tm
        ownSnapDesc = build2("your medication history on ",
          format(oohs.performed_dt_tm, "MM/DD/YYYY HH:MM;;D"))
      endif
    endif
  with nocounter, time = 30
  if (newSnapId = 0.0)
    set goOn = 0
    set outcome = "NO ALERT: no medication history on the encounter"
  elseif (newSnapBy = userId)
    set goOn = 0
    set outcome = "NO ALERT: newest medication history was performed by this user"
  elseif (newSnapPhys = 1)
    set goOn = 0
    set outcome = build2("NO ALERT: newest medication history was performed by a physician (",
      nz(mx->new_performed_position), ")")
  endif
endif


/* Acknowledgments of this rule on the encounter by ANY user (build 2026-11-25a, user request
   11/25/2026: once one physician reviews a history, no other physician is alerted for it).
   Each acknowledgment names the snapshot it reviewed; keep the newest acknowledgment per
   snapshot in wk->ack. */
if (goOn = 1)
  select into "nl:"
    ack_line = substring(1, 200, lt.long_text)
  from
    eks_dlg_event ede
    , long_text lt
    , prsnl pr
  plan ede
    where ede.encntr_id = encntrId
    and ede.dlg_name = "PHA_EKM!PHA_MEDHX_REVIEW"
    and ede.action_flag = 3
    and ede.long_text_id > 0.0
  join lt
    where lt.long_text_id = ede.long_text_id
  join pr
    where pr.person_id = outerjoin(ede.dlg_prsnl_id)
  order by
    ede.dlg_dt_tm desc
    , ede.dlg_event_id desc
  detail
    ackRows = ackRows + 1
    markPos = findstring(ACK_MARK, ack_line)
    if (markPos > 0)
      ackOne = cnvtreal(trim(piece(trim(ack_line, 3), "=", 2, "0"), 3))
      if (ackOne > 0.0 and locateval(k, 1, ackCnt, ackOne, wk->ack[k].snap_id) = 0)
        ackCnt = ackCnt + 1
        stat = alterlist(wk->ack, ackCnt)
        wk->ack[ackCnt].snap_id = ackOne
        wk->ack[ackCnt].prsnl_id = ede.dlg_prsnl_id
        if (ede.dlg_prsnl_id = userId)
          wk->ack[ackCnt].desc = build2("your review on ", format(ede.dlg_dt_tm, "MM/DD/YYYY HH:MM;;D"))
        else
          wk->ack[ackCnt].desc = build2("the review by ", trim(pr.name_full_formatted, 3), " on ",
            format(ede.dlg_dt_tm, "MM/DD/YYYY HH:MM;;D"))
        endif
      endif
    endif
  with nocounter, time = 30

  /* The acknowledged snapshot that is newest on the encounter wins, not the last click: a
     physician acknowledging an older alert window can't move the baseline back. */
  if (ackCnt > 0)
    select into "nl:"
    from orm_ord_hist_snapshot oohs
    plan oohs
      where oohs.encntr_id = encntrId
    order by
      oohs.performed_dt_tm desc
      , oohs.orm_ord_hist_snapshot_id desc
    detail
      if (ackSnapId = 0.0)
        ackPos = locateval(k, 1, ackCnt, oohs.orm_ord_hist_snapshot_id, wk->ack[k].snap_id)
        if (ackPos > 0)
          ackSnapId = oohs.orm_ord_hist_snapshot_id
          ackSnapDtTm = oohs.performed_dt_tm
          ackBy = wk->ack[ackPos].prsnl_id
          ackDesc = wk->ack[ackPos].desc
        endif
      endif
    with nocounter, time = 30
  endif
endif


/* Baseline: newest of ACK / OWN / PHYS (ties keep that order). A PHYS baseline without an ACK
   gives way to a newer admission reconciliation. Else RECON, else NONE. */
if (goOn = 1)
  set baseDtTm = 0.0
  if (ackSnapId > 0.0)
    set baseSnapId = ackSnapId
    set baseDtTm = ackSnapDtTm
    set mx->mode = "ACK"
    set mx->base_desc = ackDesc
  endif
  if (ownSnapId > 0.0)
    if (baseSnapId = 0.0 or ownSnapDtTm > baseDtTm)
      set baseSnapId = ownSnapId
      set baseDtTm = ownSnapDtTm
      set mx->mode = "OWN"
      set mx->base_desc = ownSnapDesc
    endif
  endif
  if (physSnapId > 0.0)
    if (baseSnapId = 0.0 or physSnapDtTm > baseDtTm)
      set baseSnapId = physSnapId
      set baseDtTm = physSnapDtTm
      set mx->mode = "PHYS"
      set mx->base_desc = physSnapDesc
    endif
  endif
  if (mx->mode = "PHYS" and ackSnapId = 0.0 and reconId > 0.0 and reconDtTm > physSnapDtTm)
    set baseSnapId = 0.0
    set mx->mode = "RECON"
    set mx->base_desc = reconDesc
  endif

  if (baseSnapId = 0.0 and mx->mode != "RECON")
    if (reconId > 0.0)
      set mx->mode = "RECON"
      set mx->base_desc = reconDesc
    else
      set mx->mode = "NONE"
      set mx->base_desc = "no review, physician history or admission medication reconciliation yet"
    endif
  endif

  if (baseSnapId > 0.0)
    if (baseSnapId = newSnapId)
      set goOn = 0
      set outcome = build2("NO ALERT: newest history already reviewed (", mx->mode, ")")
    endif
  endif
endif


/* Load both lists */
if (goOn = 1)
  call loadSnap(newSnapId, 0)
  if (baseSnapId > 0.0)
    call loadSnap(baseSnapId, 1)
  elseif (mx->mode = "RECON")
    call loadRecon(0)
    /* Drop reconciled orders that the newest history skipped (Prescriptions venue or TNF) */
    set keptCnt = 0
    set i = 1
    while (i <= mx->base_count)
      set skipHit = 0
      set j = 1
      while (j <= skipCnt)
        if (wk->skip[j].order_id = mx->base_orders[i].order_id)
          set skipHit = 1
        endif
        set j = j + 1
      endwhile
      if (skipHit = 1)
        set reconDropped = reconDropped + 1
      else
        set keptCnt = keptCnt + 1
        if (keptCnt < i)
          set mx->base_orders[keptCnt].order_id = mx->base_orders[i].order_id
          set mx->base_orders[keptCnt].snapshot_med = mx->base_orders[i].snapshot_med
          set mx->base_orders[keptCnt].clinical_line = mx->base_orders[i].clinical_line
          set mx->base_orders[keptCnt].venue_type = mx->base_orders[i].venue_type
          set mx->base_orders[keptCnt].compliance_status = mx->base_orders[i].compliance_status
          set mx->base_orders[keptCnt].order_last_upd = mx->base_orders[i].order_last_upd
        endif
      endif
      set i = i + 1
    endwhile
    set stat = alterlist(mx->base_orders, keptCnt)
    set mx->base_count = keptCnt
    /* Reconciliation names home meds "mnemonic (product)" while the medication history
       uses the plain mnemonic (verified 11/16/2026: "aspirin (aspirin 81 mg oral delayed
       release tablet)" vs "aspirin"). ORDER_NBR is the history component's order_id, so take
       the name from the newest history when the order is on it. Orders no longer on it keep
       the reconciliation name and show as removed. */
    set i = 1
    while (i <= mx->base_count)
      set j = 1
      while (j <= mx->new_count)
        if (mx->new_orders[j].order_id = mx->base_orders[i].order_id)
          set mx->base_orders[i].snapshot_med = mx->new_orders[j].snapshot_med
          set reconNamed = reconNamed + 1
          set j = mx->new_count
        endif
        set j = j + 1
      endwhile
      set i = i + 1
    endwhile
  endif
  /* Coded frequency and route behind every row: the order's FREQ / RXROUTE detail at the history
     row's own action (discovery FR5, 11/25/2026). RECON rows use the order's last action at or
     before the reconciliation. Then each row's comparison key, also sent to the page (sig_key). */
  if (mx->mode = "RECON")
    call reconSeq(0)
  endif
  call loadCodes(0)
  call loadCodes(1)
  call loadFreqKeys(0)
  set i = 1
  while (i <= mx->new_count)
    set mx->new_orders[i].sig_key = sigKeyOf(mx->new_orders[i].clinical_line,
      mx->new_orders[i].freq_cd, mx->new_orders[i].route_cd)
    set i = i + 1
  endwhile
  set i = 1
  while (i <= mx->base_count)
    set mx->base_orders[i].sig_key = sigKeyOf(mx->base_orders[i].clinical_line,
      mx->base_orders[i].freq_cd, mx->base_orders[i].route_cd)
    set i = i + 1
  endwhile
  set mx->new_snap_id = idTxt(newSnapId)
  set mx->person_id = idTxt(personId)
  set mx->encntr_id = idTxt(encntrId)
endif


/* Compare: added, changed, removed */
if (goOn = 1)
  set stat = alterlist(wk->bse, mx->base_count)
  set i = 1
  while (i <= mx->base_count)
    set wk->bse[i].med = medKeyOf(mx->base_orders[i].snapshot_med)
    set wk->bse[i].sig = mx->base_orders[i].sig_key
    set i = i + 1
  endwhile

  set stat = alterlist(wk->nwl, mx->new_count)
  set i = 1
  while (i <= mx->new_count)
    set wk->nwl[i].med = medKeyOf(mx->new_orders[i].snapshot_med)
    set wk->nwl[i].sig = mx->new_orders[i].sig_key
    set i = i + 1
  endwhile

  set i = 1
  while (i <= mx->new_count)
    set medFound = 0
    set sigFound = 0
    set j = 1
    while (j <= mx->base_count)
      if (wk->bse[j].med = wk->nwl[i].med)
        set medFound = 1
        if (wk->bse[j].sig = wk->nwl[i].sig)
          set sigFound = 1
        endif
      endif
      set j = j + 1
    endwhile
    if (medFound = 0)
      set mx->added_cnt = mx->added_cnt + 1
    elseif (sigFound = 0)
      set mx->changed_cnt = mx->changed_cnt + 1
    endif
    set i = i + 1
  endwhile

  set j = 1
  while (j <= mx->base_count)
    set medFound = 0
    set i = 1
    while (i <= mx->new_count)
      if (wk->nwl[i].med = wk->bse[j].med)
        set medFound = 1
      endif
      set i = i + 1
    endwhile
    if (medFound = 0)
      set mx->removed_cnt = mx->removed_cnt + 1
    endif
    set j = j + 1
  endwhile

  if ((mx->added_cnt + mx->changed_cnt + mx->removed_cnt) > 0)
    set fire = 1
    set outcome = "ALERT"
  else
    set outcome = build2("NO ALERT: no medication differences vs baseline (", mx->mode, ")")
  endif
endif


if (fire = 1)
  set log_misc1 = cnvtrectojson(mx, 9, 1)
  set retval = 100
endif

set log_message = build2(BUILD_TAG, " ", outcome,
  " | enc=", idTxt(encntrId), " user=", idTxt(userId),
  " mode=", nz(mx->mode), " snaps=", trim(cnvtstring(snapRows), 3),
  " newSnap=", idTxt(newSnapId), " ackRows=", trim(cnvtstring(ackRows), 3),
  " ackSnaps=", trim(cnvtstring(ackCnt), 3), " ackSnap=", idTxt(ackSnapId), " ackBy=", idTxt(ackBy),
  " ownSnap=", idTxt(ownSnapId), " physSnap=", idTxt(physSnapId),
  " baseSnap=", idTxt(baseSnapId), " admitRecon=", idTxt(reconId),
  " reconNamed=", trim(cnvtstring(reconNamed), 3),
  " admit=", dtTxt(regDtTm), " rxCutoff=", dtTxt(rxCutoff),
  " rxIncluded=", trim(cnvtstring(rxIncluded), 3), " rxSkipped=", trim(cnvtstring(rxSkipped), 3),
  " tnfCats=", trim(cnvtstring(tnfCats), 3), " tnfSkipped=", trim(cnvtstring(tnfSkipped), 3),
  " reconRxSkipped=", trim(cnvtstring(reconRxSkipped), 3), " reconDropped=", trim(cnvtstring(reconDropped), 3),
  " freqCoded=", trim(cnvtstring(freqCoded), 3), " routeCoded=", trim(cnvtstring(routeCoded), 3),
  " freqCodes=", trim(cnvtstring(fqN), 3), " freqSched=", trim(cnvtstring(fqSched), 3),
  " base=", trim(cnvtstring(mx->base_count), 3), " new=", trim(cnvtstring(mx->new_count), 3),
  " added=", trim(cnvtstring(mx->added_cnt), 3), " changed=", trim(cnvtstring(mx->changed_cnt), 3),
  " removed=", trim(cnvtstring(mx->removed_cnt), 3))


/* One snapshot's components into new_orders (toBase 0) or base_orders (toBase 1).
   Not compared: TNF placeholder orders (the history row's own catalog_cd in tnfCodes;
   discovery T4 showed ORM_ORD_HIST_SNAPSHOT_COMP carries CATALOG_CD), and the Prescriptions
   venue (code set 54732, meaning DISCHARGEMED) unless the prescription's ORDERS.orig_order_dt_tm
   is at or before rxCutoff (admission less 24 hours). Skipped order ids go to wk->skip so the
   RECON baseline can drop them too. */
subroutine (loadSnap(snapId=f8, toBase=i2)=null)
  set loadSnapId = snapId
  set loadToBase = toBase
  select into "nl:"
    oohsc.order_mnemonic
  from
    orm_ord_hist_snapshot_comp oohsc
    , orders o
  plan oohsc
    where oohsc.snapshot_id = loadSnapId
  join o
    where o.order_id = outerjoin(oohsc.order_id)
  order by
    cnvtupper(oohsc.order_mnemonic)
  head report
    cnt = 0
  detail
    skipRow = 0
    if (oohsc.catalog_cd > 0.0
      and findstring(concat("|", trim(cnvtstring(oohsc.catalog_cd, 20, 0), 3), "|"), tnfCodes) > 0)
      skipRow = 2
    elseif (cnvtupper(trim(uar_get_code_display(oohsc.venue_type_cd), 3)) = "PRESCRIPTIONS"
      or trim(uar_get_code_meaning(oohsc.venue_type_cd), 3) = "DISCHARGEMED")
      if (rxCutoff > 0.0 and o.order_id > 0.0 and o.orig_order_dt_tm > 0.0
        and o.orig_order_dt_tm <= rxCutoff)
        if (loadToBase = 0)
          rxIncluded = rxIncluded + 1
        endif
      else
        skipRow = 1
      endif
    endif
    if (skipRow > 0)
      if (skipRow = 1)
        rxSkipped = rxSkipped + 1
      else
        tnfSkipped = tnfSkipped + 1
      endif
      skipCnt = skipCnt + 1
      stat = alterlist(wk->skip, skipCnt)
      wk->skip[skipCnt].order_id = oohsc.order_id
    else
      cnt = cnt + 1
      if (loadToBase = 1)
        if (mod(cnt, 10) = 1)
          stat = alterlist(mx->base_orders, cnt + 9)
        endif
        mx->base_orders[cnt].order_id = oohsc.order_id
        mx->base_orders[cnt].snapshot_med = trim(oohsc.order_mnemonic, 3)
        mx->base_orders[cnt].clinical_line = trim(oohsc.clinical_display_line, 3)
        mx->base_orders[cnt].venue_type = trim(uar_get_code_display(oohsc.venue_type_cd), 3)
        mx->base_orders[cnt].compliance_status = trim(uar_get_code_display(oohsc.compliance_status_cd), 3)
        mx->base_orders[cnt].order_last_upd = format(oohsc.order_last_upd_dt_tm, "MM/DD/YYYY HH:MM;;D")
        mx->base_orders[cnt].action_seq = oohsc.action_sequence
      else
        if (mod(cnt, 10) = 1)
          stat = alterlist(mx->new_orders, cnt + 9)
        endif
        mx->new_orders[cnt].order_id = oohsc.order_id
        mx->new_orders[cnt].snapshot_med = trim(oohsc.order_mnemonic, 3)
        mx->new_orders[cnt].clinical_line = trim(oohsc.clinical_display_line, 3)
        mx->new_orders[cnt].venue_type = trim(uar_get_code_display(oohsc.venue_type_cd), 3)
        mx->new_orders[cnt].compliance_status = trim(uar_get_code_display(oohsc.compliance_status_cd), 3)
        mx->new_orders[cnt].order_last_upd = format(oohsc.order_last_upd_dt_tm, "MM/DD/YYYY HH:MM;;D")
        mx->new_orders[cnt].action_seq = oohsc.action_sequence
      endif
    endif
  foot report
    if (loadToBase = 1)
      stat = alterlist(mx->base_orders, cnt)
      mx->base_count = cnt
    else
      stat = alterlist(mx->new_orders, cnt)
      mx->new_count = cnt
    endif
  with nocounter, time = 30
end


/* Home meds addressed in admission reconciliation (newest action per order) into base_orders.
   Only rows with a reconciliation action (continue_order_ind 1-4) and an order that is a
   home med (orig_ord_as_flag 2 and up) or a prescription (1) written at or before rxCutoff,
   the same rule as loadSnap. Inpatient orders written during reconciliation (0) and other
   prescriptions are left out. */
subroutine (loadRecon(dummy=i2)=null)
  select into "nl:"
  from
    order_recon orc
    , order_recon_detail ordd
    , orders o
  plan orc
    where orc.encntr_id = encntrId
    and orc.recon_type_flag = 1
  join ordd
    where ordd.order_recon_id = orc.order_recon_id
    and ordd.continue_order_ind > 0
    and ordd.order_nbr > 0.0
  join o
    where o.order_id = ordd.order_nbr
    and o.orig_ord_as_flag > 0
  order by
    ordd.order_nbr
    , orc.performed_dt_tm desc
  head report
    cnt = 0
  head ordd.order_nbr
    if (findstring(concat("|", trim(cnvtstring(o.catalog_cd, 20, 0), 3), "|"), tnfCodes) > 0)
      tnfSkipped = tnfSkipped + 1
    elseif (o.orig_ord_as_flag = 1
      and (rxCutoff = 0.0 or o.orig_order_dt_tm = 0.0 or o.orig_order_dt_tm > rxCutoff))
      reconRxSkipped = reconRxSkipped + 1
    else
      cnt = cnt + 1
      if (mod(cnt, 10) = 1)
        stat = alterlist(mx->base_orders, cnt + 9)
      endif
      mx->base_orders[cnt].order_id = ordd.order_nbr
      mx->base_orders[cnt].snapshot_med = trim(ordd.order_mnemonic, 3)
      mx->base_orders[cnt].clinical_line = trim(ordd.clinical_display_line, 3)
      mx->base_orders[cnt].venue_type = "Admission reconciliation"
      if (ordd.continue_order_ind = 1)
        mx->base_orders[cnt].compliance_status = "Continue"
      elseif (ordd.continue_order_ind = 2)
        mx->base_orders[cnt].compliance_status = "Do not continue"
      elseif (ordd.continue_order_ind = 3)
        mx->base_orders[cnt].compliance_status = "Continue with changes"
      else
        mx->base_orders[cnt].compliance_status = "Acknowledge"
      endif
      mx->base_orders[cnt].order_last_upd = format(orc.performed_dt_tm, "MM/DD/YYYY HH:MM;;D")
    endif
  foot report
    stat = alterlist(mx->base_orders, cnt)
    mx->base_count = cnt
  with nocounter, time = 30
end


/* Uppercase, trimmed, single spaces */
subroutine (normTxt(s=vc)=vc)
  declare nt = vc with protect, noconstant(" ")
  set nt = cnvtupper(trim(s, 3))
  while (findstring("  ", nt) > 0)
    set nt = replace(nt, "  ", " ", 0)
  endwhile
  return(nt)
end


subroutine (medKeyOf(s=vc)=vc)
  declare mk = vc with protect, noconstant(" ")
  set mk = normTxt(s)
  if (textlen(mk) = 0)
    set mk = "(NO MNEMONIC)"
  endif
  return(mk)
end


/* Comparison key: dose | route | frequency | PRN flag. Dose and PRN come from the text
   "dose, route, frequency, ..." (doseKeyOf, a port of the page's old doseKey). Route and frequency
   come from the order's codes (routeKeyCd, freqKeyCd); a row without a code falls back to its
   text, uppercased ("T:"). A line with no codes and under three parts is compared whole. */
subroutine (sigKeyOf(line=vc, fCd=f8, rCd=f8)=vc)
  declare sk = vc with protect, noconstant(" ")
  declare st = vc with protect, noconstant(" ")
  declare s0 = vc with protect, noconstant(" ")
  declare s1 = vc with protect, noconstant(" ")
  declare s2 = vc with protect, noconstant(" ")
  declare s3 = vc with protect, noconstant(" ")
  declare sx = vc with protect, noconstant(" ")
  declare si = i4 with protect, noconstant(4)
  declare sprn = i2 with protect, noconstant(0)
  set st = replace(trim(line, 3), ", ", "|", 0)
  set s2 = piece(st, "|", 3, "~NONE~")
  if (s2 = "~NONE~" and fCd <= 0.0 and rCd <= 0.0)
    set sk = concat("RAW:", normTxt(line))
  else
    set s0 = doseKeyOf(piece(st, "|", 1, " "))
    if (rCd > 0.0)
      set s1 = routeKeyCd(rCd)
    else
      set s1 = concat("T:", normTxt(piece(st, "|", 2, " ")))
    endif
    if (s2 != "~NONE~")
      if (findstring(" PRN ", concat(" ", normTxt(s2), " ")) > 0)
        set sprn = 1
      endif
    endif
    if (fCd > 0.0)
      set s3 = freqKeyCd(fCd)
    elseif (s2 != "~NONE~")
      set s3 = concat("T:", normTxt(s2))
    else
      set s3 = "T:"
    endif
    set sx = piece(st, "|", si, "~NONE~")
    while (sx != "~NONE~")
      set sx = normTxt(sx)
      if (substring(1, 3, sx) = "PRN")
        set sprn = 1
      elseif (substring(1, 9, sx) = "AS NEEDED")
        set sprn = 1
      endif
      set si = si + 1
      set sx = piece(st, "|", si, "~NONE~")
    endwhile
    set sk = build2(s0, "|", s1, "|", s3, "|PRN=", trim(cnvtstring(sprn), 3))
  endif
  return(sk)
end


/* Strength in mg (or units, or another unit word) wins over a form count (2 tab); else the text */
subroutine (doseKeyOf(d=vc)=vc)
  declare dw = vc with protect, noconstant(" ")
  declare dCur = vc with protect, noconstant(" ")
  declare dNext = vc with protect, noconstant(" ")
  declare dMap = vc with protect, noconstant(" ")
  declare dStr = vc with protect, noconstant(" ")
  declare dVol = vc with protect, noconstant(" ")
  declare dOut = vc with protect, noconstant(" ")
  declare dPos = i4 with protect, noconstant(1)
  declare dQty = f8 with protect, noconstant(0.0)
  set dw = normTxt(d)
  set dCur = piece(dw, " ", 1, "~END~")
  set dNext = piece(dw, " ", 2, "~END~")
  while (dNext != "~END~")
    if (isNumW(dCur) = 1)
      set dQty = toNumW(dCur)
      set dMap = mapGet(MASS_U, dNext)
      if (textlen(trim(dMap, 3)) > 0)
        if (textlen(trim(dStr, 3)) = 0)
          set dStr = concat("MG:", fmtN(dQty * cnvtreal(dMap)))
        endif
      elseif (findstring(concat("|", dNext, "|"), UNIT_U) > 0)
        if (textlen(trim(dStr, 3)) = 0)
          set dStr = concat("UNIT:", fmtN(dQty))
        endif
      else
        set dMap = mapGet(FORM_U, dNext)
        if (textlen(trim(dMap, 3)) > 0)
          if (textlen(trim(dVol, 3)) = 0)
            set dVol = concat(trim(dMap, 3), ":", fmtN(dQty))
          endif
        elseif (textlen(trim(dStr, 3)) = 0)
          set dStr = concat(dNext, ":", fmtN(dQty))
        endif
      endif
    endif
    set dPos = dPos + 1
    set dCur = dNext
    set dNext = piece(dw, " ", dPos + 1, "~END~")
  endwhile
  if (textlen(trim(dStr, 3)) > 0)
    set dOut = concat("S=", dStr)
  elseif (textlen(trim(dVol, 3)) > 0)
    set dOut = concat("V=", dVol)
  else
    set dOut = concat("T=", dw)
  endif
  return(dOut)
end


/* Route code (code set 4001) to a key: ROUTE_SAME first, then the display uppercased with
   leading "Z"s and anything not a letter or digit removed, so an inactive "zzSwish and Spit"
   matches "Swish and Spit" and "G TUBE" matches "GTUBE" */
subroutine (routeKeyCd(cd=f8)=vc)
  declare rc = f8 with protect, noconstant(0.0)
  declare rMap = vc with protect, noconstant(" ")
  declare rk = vc with protect, noconstant(" ")
  set rc = cd
  set rMap = mapGet(ROUTE_SAME, idTxt(cd))
  if (textlen(trim(rMap, 3)) > 0)
    set rc = cnvtreal(rMap)
  endif
  set rk = cnvtupper(trim(uar_get_code_display(rc), 3))
  while (textlen(rk) > 0 and substring(1, 1, rk) = "Z")
    set rk = substring(2, textlen(rk) - 1, rk)
  endwhile
  set rk = cnvtalphanum(rk)
  if (textlen(trim(rk, 3)) = 0)
    set rk = concat("CD:", idTxt(rc))
  endif
  return(rk)
end


/* Frequency code after FREQ_SAME */
subroutine (freqSame(cd=f8)=f8)
  declare fsMap = vc with protect, noconstant(" ")
  declare fsCd = f8 with protect, noconstant(0.0)
  set fsCd = cd
  set fsMap = mapGet(FREQ_SAME, idTxt(cd))
  if (textlen(trim(fsMap, 3)) > 0)
    set fsCd = cnvtreal(fsMap)
  endif
  return(fsCd)
end


/* Frequency code (code set 4003) to a key: W:<doses per week> from loadFreqKeys, or CD:<code>
   for a frequency with no times-per-day or interval schedule (days of the week, once, as directed) */
subroutine (freqKeyCd(cd=f8)=vc)
  declare fk = vc with protect, noconstant(" ")
  declare fkCd = f8 with protect, noconstant(0.0)
  declare fkPos = i4 with protect, noconstant(0)
  set fkCd = freqSame(cd)
  set fk = concat("CD:", idTxt(fkCd))
  set fkPos = locateval(k2, 1, fqN, fkCd, wk->fq[k2].cd)
  if (fkPos > 0)
    set fk = wk->fq[fkPos].key
  endif
  return(fk)
end


/* RECON baseline: each reconciled order's last action at or before the reconciliation */
subroutine (reconSeq(dummy=i2)=null)
  set codN = mx->base_count
  if (codN > 0)
    select into "nl:"
    from
      order_action oa
    plan oa
      where expand(k, 1, codN, oa.order_id, mx->base_orders[k].order_id)
      and oa.action_dt_tm <= cnvtdatetime(reconDtTm)
    order by
      oa.order_id
      , oa.action_sequence desc
    head oa.order_id
      codPos = locateval(k2, 1, codN, oa.order_id, mx->base_orders[k2].order_id)
      if (codPos > 0)
        mx->base_orders[codPos].action_seq = oa.action_sequence
      endif
    with nocounter, time = 30
  endif
end


/* FREQ and RXROUTE codes for new_orders (toBase 0) or base_orders (toBase 1): for each order, the
   detail with the highest action sequence at or below the row's action_seq */
subroutine (loadCodes(toBase=i2)=null)
  declare ci = i4 with protect, noconstant(0)
  if (toBase = 1)
    set codN = mx->base_count
  else
    set codN = mx->new_count
  endif
  set stat = alterlist(wk->cod, 0)
  set stat = alterlist(wk->cod, codN)
  set ci = 1
  while (ci <= codN)
    if (toBase = 1)
      set wk->cod[ci].order_id = mx->base_orders[ci].order_id
      set wk->cod[ci].seq = mx->base_orders[ci].action_seq
    else
      set wk->cod[ci].order_id = mx->new_orders[ci].order_id
      set wk->cod[ci].seq = mx->new_orders[ci].action_seq
    endif
    set ci = ci + 1
  endwhile
  if (codN > 0)
    select into "nl:"
    from
      order_detail od
    plan od
      where expand(k, 1, codN, od.order_id, wk->cod[k].order_id)
      and od.oe_field_meaning in ("FREQ", "RXROUTE")
    order by
      od.order_id
      , od.action_sequence desc
    detail
      codPos = locateval(k2, 1, codN, od.order_id, wk->cod[k2].order_id)
      if (codPos > 0)
        if (od.action_sequence <= wk->cod[codPos].seq)
          if (od.oe_field_meaning = "FREQ" and wk->cod[codPos].freq_set = 0)
            wk->cod[codPos].freq_set = 1
            wk->cod[codPos].freq_cd = od.oe_field_value
          elseif (od.oe_field_meaning = "RXROUTE" and wk->cod[codPos].route_set = 0)
            wk->cod[codPos].route_set = 1
            wk->cod[codPos].route_cd = od.oe_field_value
          endif
        endif
      endif
    with nocounter, time = 30
  endif
  set ci = 1
  while (ci <= codN)
    if (wk->cod[ci].freq_cd > 0.0)
      set freqCoded = freqCoded + 1
    endif
    if (wk->cod[ci].route_cd > 0.0)
      set routeCoded = routeCoded + 1
    endif
    if (toBase = 1)
      set mx->base_orders[ci].freq_cd = wk->cod[ci].freq_cd
      set mx->base_orders[ci].route_cd = wk->cod[ci].route_cd
    else
      set mx->new_orders[ci].freq_cd = wk->cod[ci].freq_cd
      set mx->new_orders[ci].route_cd = wk->cod[ci].route_cd
    endif
    set ci = ci + 1
  endwhile
end


/* Doses per week for every frequency code on either list (after FREQ_SAME), from the generic
   FREQUENCY_SCHEDULE rows (PARENT_ENTITY_ID 0; FR2 showed every code in use with a schedule has
   one, and its active rows agree). Type 1 (times of day): MAX_EVENT_PER_DAY x 7. Type 3
   (interval): INTERVAL in INTERVAL_UNITS 1 minutes, 2 hours, 3 days, 4 weeks. Active rows first. */
subroutine (loadFreqKeys(dummy=i2)=null)
  declare fi = i4 with protect, noconstant(0)
  declare fCd = f8 with protect, noconstant(0.0)
  set fqN = 0
  set stat = alterlist(wk->fq, 0)
  set rowCnt = mx->new_count + mx->base_count
  set fi = 1
  while (fi <= rowCnt)
    if (fi <= mx->new_count)
      set fCd = mx->new_orders[fi].freq_cd
    else
      set fCd = mx->base_orders[fi - mx->new_count].freq_cd
    endif
    if (fCd > 0.0)
      set fCd = freqSame(fCd)
      if (locateval(k2, 1, fqN, fCd, wk->fq[k2].cd) = 0)
        set fqN = fqN + 1
        set stat = alterlist(wk->fq, fqN)
        set wk->fq[fqN].cd = fCd
      endif
    endif
    set fi = fi + 1
  endwhile
  if (fqN > 0)
    select into "nl:"
    from
      frequency_schedule fs
    plan fs
      where expand(k, 1, fqN, fs.frequency_cd, wk->fq[k].cd)
      and fs.parent_entity_id = 0.0
    order by
      fs.frequency_cd
      , fs.active_ind desc
      , fs.frequency_id
    detail
      fqPos = locateval(k2, 1, fqN, fs.frequency_cd, wk->fq[k2].cd)
      if (fqPos > 0)
        if (wk->fq[fqPos].done = 0)
          fqWeek = 0.0
          if (fs.frequency_type = 1 and fs.max_event_per_day > 0)
            fqWeek = 7.0 * cnvtreal(fs.max_event_per_day)
          elseif (fs.frequency_type = 3 and fs.interval > 0)
            if (fs.interval_units = 1)
              fqWeek = 10080.0 / cnvtreal(fs.interval)
            elseif (fs.interval_units = 2)
              fqWeek = 168.0 / cnvtreal(fs.interval)
            elseif (fs.interval_units = 3)
              fqWeek = 7.0 / cnvtreal(fs.interval)
            elseif (fs.interval_units = 4)
              fqWeek = 1.0 / cnvtreal(fs.interval)
            endif
          endif
          if (fqWeek > 0.0)
            wk->fq[fqPos].done = 1
            wk->fq[fqPos].key = concat("W:", fmtN(fqWeek))
            fqSched = fqSched + 1
          endif
        endif
      endif
    with nocounter, time = 30
  endif
  set fi = 1
  while (fi <= fqN)
    if (wk->fq[fi].done = 0)
      set wk->fq[fi].key = concat("CD:", idTxt(wk->fq[fi].cd))
    endif
    set fi = fi + 1
  endwhile
end


/* "|KEY=VALUE|" table lookup; blank when the key isn't there */
subroutine (mapGet(tbl=vc, k=vc)=vc)
  declare mgKey = vc with protect, noconstant(" ")
  declare mgVal = vc with protect, noconstant(" ")
  declare mgPos = i4 with protect, noconstant(0)
  set mgKey = concat("|", trim(k, 3), "=")
  set mgPos = findstring(mgKey, tbl)
  if (textlen(trim(k, 3)) > 0 and mgPos > 0)
    set mgVal = substring(mgPos + textlen(mgKey), textlen(tbl), tbl)
    set mgVal = piece(mgVal, "|", 1, " ")
  endif
  return(mgVal)
end


/* At least one digit, and only digits, "." and "," */
subroutine (isNumW(w=vc)=i2)
  declare nwLen = i4 with protect, noconstant(0)
  declare nwPos = i4 with protect, noconstant(1)
  declare nwCh = vc with protect, noconstant(" ")
  declare nwDigit = i2 with protect, noconstant(0)
  declare nwBad = i2 with protect, noconstant(0)
  set nwLen = textlen(trim(w, 3))
  while (nwPos <= nwLen and nwBad = 0)
    set nwCh = substring(nwPos, 1, w)
    if (findstring(nwCh, "0123456789") > 0)
      set nwDigit = 1
    elseif (nwCh != "." and nwCh != ",")
      set nwBad = 1
    endif
    set nwPos = nwPos + 1
  endwhile
  if (nwBad = 1)
    set nwDigit = 0
  endif
  return(nwDigit)
end


subroutine (toNumW(w=vc)=f8)
  return(cnvtreal(replace(trim(w, 3), ",", "", 0)))
end


/* Number rounded to 4 decimals, as text (the page's fmtNum compares the same way) */
subroutine (fmtN(v=f8)=vc)
  return(trim(cnvtstring(round(v * 10000.0, 0), 20, 0), 3))
end


subroutine (idTxt(v=f8)=vc)
  return(trim(cnvtstring(v, 20, 0), 3))
end


/* Date and time for the audit; "none" when unset */
subroutine (dtTxt(v=dq8)=vc)
  declare dt = vc with protect, noconstant("none")
  if (v > 0.0)
    set dt = format(v, "MM/DD/YYYY HH:MM;;D")
  endif
  return(dt)
end


/* The audit cuts log_message at an empty value; log "none" instead */
subroutine (nz(s=vc)=vc)
  declare z = vc with protect, noconstant("none")
  if (textlen(trim(s, 3)) > 0)
    set z = trim(s, 3)
  endif
  return(z)
end


end
go

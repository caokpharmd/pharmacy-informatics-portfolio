/*
 * PrefMaint (Chart level, Discern Report):
 *   REPORT_NAME  = pha_med_hist_mp:group1
 *   REPORT_PARAM = "MINE", $PAT_PersonID$, $VIS_EncntrID$
 *   VIEW_CAPTION = Medication History Comparison
 *
 * Two tabs:
 *   Medication History Comparison: newest pharmacy vs newest nonpharmacy medication history.
 *   Medication History Acknowledgements (added 12/03/2026): every PHA_MEDHX_REVIEW alert on this
 *     encounter from EKS_DLG_EVENT (DLG_NAME "PHA_EKM!PHA_MEDHX_REVIEW"). ACTION_FLAG 3 =
 *     acknowledged (text "MEDHX ACK SNAP=<snapshot id>" names the history reviewed); 0 = closed
 *     without acknowledging. Shows who, when and the history reviewed; when the newest history
 *     has no acknowledgment, a "Not yet acknowledged" row heads the table.
*/
drop program pha_med_hist_mp:group1 go
create program pha_med_hist_mp:group1


prompt
  "Output to File/Printer/MINE" = "MINE"
  , "Person ID" = 0.0
  , "Encounter ID" = 0.0
with OUTDEV, PID, EID


free record mh
record mh (
  1 patient_name = vc
  1 fin = vc
  1 pharm_hist_date = vc
  1 pharm_performed_by = vc
  1 pharm_performed_position = vc
  1 pharm_count = i2
  1 pharm_orders [*]
    2 order_id = f8
    2 order_last_upd = vc
    2 snapshot_med = vc
    2 clinical_line = vc
    2 venue_type = vc
    2 compliance_status = vc
    2 order_comment = vc
  1 nurse_hist_date = vc
  1 nurse_performed_by = vc
  1 nurse_performed_position = vc
  1 nurse_count = i2
  1 nurse_orders [*]
    2 order_id = f8
    2 order_last_upd = vc
    2 snapshot_med = vc
    2 clinical_line = vc
    2 venue_type = vc
    2 compliance_status = vc
    2 order_comment = vc
  1 newer_hist = vc
  1 newest_hist_date = vc
  1 newest_hist_by = vc
  1 newest_hist_position = vc
  1 ack_count = i4
  1 close_count = i4
  1 event_count = i4
  1 ack_events [*]
    2 event_dt = vc
    2 prsnl_name = vc
    2 prsnl_position = vc
    2 outcome = vc
    2 action_flag = i4
    2 snap_id = f8
    2 hist_date = vc
    2 hist_by = vc
    2 hist_position = vc
    2 hist_newest = i2
)


/* Acknowledgments tab work list: every snapshot on the encounter (newest first) */
free record aw
record aw (
  1 snap_cnt = i4
  1 snaps [*]
    2 snap_id = f8
    2 dt = dq8
    2 by_name = vc
    2 by_position = vc
)


free record ocmt
record ocmt (
  1 cnt = i4
  1 qual [*]
    2 order_id = f8
    2 comment_txt = vc
)


declare personId = f8 with noconstant(cnvtreal($PID))
declare encntrId = f8 with noconstant(cnvtreal($EID))
declare finType = f8 with constant(1077.00)
declare encounterOk = i2 with noconstant(0)
declare posDisp = vc with noconstant("")
declare posKey = vc with noconstant("")
declare isPharmPos = i2 with noconstant(0)
declare pharmSnapId = f8 with noconstant(0.0)
declare nurseSnapId = f8 with noconstant(0.0)
declare pharmHistDtTm = dq8 with noconstant(0.0)
declare nurseHistDtTm = dq8 with noconstant(0.0)
declare jsonOut = vc with noconstant("{}")
declare htmlHead = vc with noconstant("")
declare htmlTail = vc with noconstant("")
declare patientLineHtml = vc with noconstant("")
declare pharmTitleHtml = vc with noconstant("Pharmacy medication history")
declare nurseTitleHtml = vc with noconstant("Nonpharmacy medication history")
declare recentMarkHtml = vc with noconstant(" <span class='recentMark'>(More Recent)</span>")
declare sameMarkHtml = vc with noconstant(" <span class='recentMark'>Same time</span>")
declare oi = i4 with noconstant(0)
declare ci = i4 with noconstant(0)
declare piece = vc with noconstant("")
declare commentSnapId = f8 with noconstant(0.0)
declare ACK_MARK = vc with constant("MEDHX ACK SNAP=")
declare htmlAck = vc with noconstant("")
declare ackLine = vc with noconstant("")
declare markPos = i4 with noconstant(0)
declare evCnt = i4 with noconstant(0)
declare ei = i4 with noconstant(0)
declare si = i4 with noconstant(0)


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
      mh->patient_name = trim(p.name_full_formatted, 3)
      mh->fin = trim(ea.alias, 3)
    endif
  with time = 30, nocounter, maxrec = 1
endif


if (encounterOk = 1)
  select into "nl:"
  from
    orm_ord_hist_snapshot oohs
    , prsnl pr
    , code_value cv
  plan oohs
    where oohs.encntr_id = encntrId
  join pr
    where pr.person_id = oohs.performed_person_id
    and pr.active_ind = 1
  join cv
    where cv.code_value = pr.position_cd
    and cv.code_set = 88
  order by
    oohs.performed_dt_tm desc
    , oohs.orm_ord_hist_snapshot_id desc
  detail
    posDisp = cnvtupper(trim(cv.display, 3))
    posKey = cnvtupper(trim(cv.display_key, 3))
    isPharmPos = 0
    if (operator(posDisp, "LIKE", "PHARMNET*") = 1)
      isPharmPos = 1
    elseif (operator(posKey, "LIKE", "PHARMNET*") = 1)
      isPharmPos = 1
    endif
    if (pharmSnapId = 0.0)
      if (isPharmPos = 1)
        pharmSnapId = oohs.orm_ord_hist_snapshot_id
        pharmHistDtTm = oohs.performed_dt_tm
        mh->pharm_hist_date = format(oohs.performed_dt_tm, "MM/DD/YYYY HH:MM;;D")
        mh->pharm_performed_by = trim(pr.name_full_formatted, 3)
        mh->pharm_performed_position = trim(cv.display, 3)
      endif
    endif
    if (nurseSnapId = 0.0)
      if (isPharmPos = 0)
        nurseSnapId = oohs.orm_ord_hist_snapshot_id
        nurseHistDtTm = oohs.performed_dt_tm
        mh->nurse_hist_date = format(oohs.performed_dt_tm, "MM/DD/YYYY HH:MM;;D")
        mh->nurse_performed_by = trim(pr.name_full_formatted, 3)
        mh->nurse_performed_position = trim(cv.display, 3)
      endif
    endif
  with time = 30, nocounter


  if ((pharmSnapId > 0.0) and (nurseSnapId > 0.0))
    if (pharmHistDtTm > nurseHistDtTm)
      set mh->newer_hist = "PHARM"
    elseif (nurseHistDtTm > pharmHistDtTm)
      set mh->newer_hist = "NURSE"
    else
      set mh->newer_hist = "SAME"
    endif
  endif


  if (pharmSnapId > 0.0)
    select into "nl:"
      oohsc.order_mnemonic
    from
      orm_ord_hist_snapshot_comp oohsc
    plan oohsc
      where oohsc.snapshot_id = pharmSnapId
    order by
      cnvtupper(oohsc.order_mnemonic)
    head report
      cnt = 0
    detail
      cnt = cnt + 1
      if (mod(cnt, 10) = 1)
        stat = alterlist(mh->pharm_orders, cnt + 9)
      endif
      mh->pharm_orders[cnt].order_id = oohsc.order_id
      mh->pharm_orders[cnt].order_last_upd = format(oohsc.order_last_upd_dt_tm, "MM/DD/YYYY HH:MM;;D")
      mh->pharm_orders[cnt].snapshot_med = trim(oohsc.order_mnemonic, 3)
      mh->pharm_orders[cnt].clinical_line = trim(oohsc.clinical_display_line, 3)
      mh->pharm_orders[cnt].venue_type = trim(uar_get_code_display(oohsc.venue_type_cd), 3)
      mh->pharm_orders[cnt].compliance_status = trim(uar_get_code_display(oohsc.compliance_status_cd), 3)
    foot report
      stat = alterlist(mh->pharm_orders, cnt)
      mh->pharm_count = cnt
    with time = 30, nocounter


    call loadOrderComments(pharmSnapId)
    set oi = 1
    while (oi <= mh->pharm_count)
      set ci = 1
      while (ci <= ocmt->cnt)
        if (ocmt->qual[ci].order_id = mh->pharm_orders[oi].order_id)
          if (textlen(trim(mh->pharm_orders[oi].order_comment, 3)) > 0)
            set mh->pharm_orders[oi].order_comment = concat(
              mh->pharm_orders[oi].order_comment, " | ", ocmt->qual[ci].comment_txt)
          else
            set mh->pharm_orders[oi].order_comment = ocmt->qual[ci].comment_txt
          endif
        endif
        set ci = ci + 1
      endwhile
      set oi = oi + 1
    endwhile
  endif


  if (nurseSnapId > 0.0)
    select into "nl:"
      oohsc.order_mnemonic
    from
      orm_ord_hist_snapshot_comp oohsc
    plan oohsc
      where oohsc.snapshot_id = nurseSnapId
    order by
      cnvtupper(oohsc.order_mnemonic)
    head report
      cnt = 0
    detail
      cnt = cnt + 1
      if (mod(cnt, 10) = 1)
        stat = alterlist(mh->nurse_orders, cnt + 9)
      endif
      mh->nurse_orders[cnt].order_id = oohsc.order_id
      mh->nurse_orders[cnt].order_last_upd = format(oohsc.order_last_upd_dt_tm, "MM/DD/YYYY HH:MM;;D")
      mh->nurse_orders[cnt].snapshot_med = trim(oohsc.order_mnemonic, 3)
      mh->nurse_orders[cnt].clinical_line = trim(oohsc.clinical_display_line, 3)
      mh->nurse_orders[cnt].venue_type = trim(uar_get_code_display(oohsc.venue_type_cd), 3)
      mh->nurse_orders[cnt].compliance_status = trim(uar_get_code_display(oohsc.compliance_status_cd), 3)
    foot report
      stat = alterlist(mh->nurse_orders, cnt)
      mh->nurse_count = cnt
    with time = 30, nocounter


    call loadOrderComments(nurseSnapId)
    set oi = 1
    while (oi <= mh->nurse_count)
      set ci = 1
      while (ci <= ocmt->cnt)
        if (ocmt->qual[ci].order_id = mh->nurse_orders[oi].order_id)
          if (textlen(trim(mh->nurse_orders[oi].order_comment, 3)) > 0)
            set mh->nurse_orders[oi].order_comment = concat(
              mh->nurse_orders[oi].order_comment, " | ", ocmt->qual[ci].comment_txt)
          else
            set mh->nurse_orders[oi].order_comment = ocmt->qual[ci].comment_txt
          endif
        endif
        set ci = ci + 1
      endwhile
      set oi = oi + 1
    endwhile
  endif
endif


/* Acknowledgments tab: PHA_MEDHX_REVIEW alert events on this encounter */
if (encounterOk = 1)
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
  head report
    aw->snap_cnt = 0
  detail
    aw->snap_cnt = aw->snap_cnt + 1
    if (mod(aw->snap_cnt, 10) = 1)
      stat = alterlist(aw->snaps, aw->snap_cnt + 9)
    endif
    aw->snaps[aw->snap_cnt].snap_id = oohs.orm_ord_hist_snapshot_id
    aw->snaps[aw->snap_cnt].dt = oohs.performed_dt_tm
    aw->snaps[aw->snap_cnt].by_name = trim(pr.name_full_formatted, 3)
    aw->snaps[aw->snap_cnt].by_position = trim(uar_get_code_display(pr.position_cd), 3)
  foot report
    stat = alterlist(aw->snaps, aw->snap_cnt)
  with time = 30, nocounter

  if (aw->snap_cnt > 0)
    set mh->newest_hist_date = format(aw->snaps[1].dt, "MM/DD/YYYY HH:MM;;D")
    set mh->newest_hist_by = aw->snaps[1].by_name
    set mh->newest_hist_position = aw->snaps[1].by_position
  endif

  select into "nl:"
    ack_txt = substring(1, 200, lt.long_text)
  from
    eks_dlg_event ede
    , long_text lt
    , prsnl pr
  plan ede
    where ede.encntr_id = encntrId
    and ede.dlg_name = "PHA_EKM!PHA_MEDHX_REVIEW"
  join lt
    where lt.long_text_id = outerjoin(ede.long_text_id)
  join pr
    where pr.person_id = outerjoin(ede.dlg_prsnl_id)
  order by
    ede.dlg_dt_tm desc
    , ede.dlg_event_id desc
  head report
    evCnt = 0
  detail
    evCnt = evCnt + 1
    if (mod(evCnt, 10) = 1)
      stat = alterlist(mh->ack_events, evCnt + 9)
    endif
    mh->ack_events[evCnt].event_dt = format(ede.dlg_dt_tm, "MM/DD/YYYY HH:MM;;D")
    mh->ack_events[evCnt].prsnl_name = trim(pr.name_full_formatted, 3)
    mh->ack_events[evCnt].prsnl_position = trim(uar_get_code_display(pr.position_cd), 3)
    mh->ack_events[evCnt].action_flag = ede.action_flag
    if (ede.action_flag = 3)
      mh->ack_events[evCnt].outcome = "ACK"
      mh->ack_count = mh->ack_count + 1
    elseif (ede.action_flag = 0)
      mh->ack_events[evCnt].outcome = "CLOSED"
      mh->close_count = mh->close_count + 1
    else
      mh->ack_events[evCnt].outcome = "OTHER"
    endif
    ackLine = trim(ack_txt, 3)
    markPos = findstring(ACK_MARK, ackLine)
    if (markPos > 0)
      mh->ack_events[evCnt].snap_id = cnvtreal(trim(substring(markPos + textlen(ACK_MARK), 40, ackLine), 3))
    endif
  foot report
    stat = alterlist(mh->ack_events, evCnt)
    mh->event_count = evCnt
  with time = 30, nocounter, maxcol = 300

  /* The history each acknowledgment names */
  set ei = 1
  while (ei <= mh->event_count)
    if (mh->ack_events[ei].snap_id > 0.0)
      set si = 1
      while (si <= aw->snap_cnt)
        if (aw->snaps[si].snap_id = mh->ack_events[ei].snap_id)
          set mh->ack_events[ei].hist_date = format(aw->snaps[si].dt, "MM/DD/YYYY HH:MM;;D")
          set mh->ack_events[ei].hist_by = aw->snaps[si].by_name
          set mh->ack_events[ei].hist_position = aw->snaps[si].by_position
          if (si = 1)
            set mh->ack_events[ei].hist_newest = 1
          endif
          set si = aw->snap_cnt
        endif
        set si = si + 1
      endwhile
    endif
    set ei = ei + 1
  endwhile
endif


if (textlen(trim(mh->patient_name, 3)) > 0)
  set patientLineHtml = build2(
    "<b>PATIENT_NAME:</b> ", htmlEsc(mh->patient_name),
    "&nbsp;&nbsp;<b>FIN:</b> ", htmlEsc(mh->fin))
elseif (encntrId <= 0.0)
  set patientLineHtml = concat(
    "No encounter id was passed to the view. PrefMaint REPORT_PARAM must pass ",
    "MINE, the chart person id, and the visit encounter id, ",
    "and the chart must have a selected visit.")
else
  set patientLineHtml = "No active encounter was found for this visit."
endif


if (mh->newer_hist = "PHARM")
  set pharmTitleHtml = concat("Pharmacy medication history", recentMarkHtml)
elseif (mh->newer_hist = "NURSE")
  set nurseTitleHtml = concat("Nonpharmacy medication history", recentMarkHtml)
elseif (mh->newer_hist = "SAME")
  set pharmTitleHtml = concat("Pharmacy medication history", sameMarkHtml)
  set nurseTitleHtml = concat("Nonpharmacy medication history", sameMarkHtml)
endif


set jsonOut = cnvtrectojson(mh, 9, 1)
set htmlHead = buildPageHead(null)
set htmlTail = buildPageTail(null)
set htmlAck = buildAckPart(null)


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
  row +1
  col 0
  call print(htmlAck)
with nocounter, noheading, format = variable, maxcol = 32000, maxrow = 10


subroutine (buildPageHead(null)=vc)
  declare h = c1 with protect, constant(char(35))
  return(build2(
    ^<!DOCTYPE html>^,
    ^<html><head>^,
    ^<meta http-equiv="Content-Type" content="text/html; charset=utf-8"/>^,
    ^<meta http-equiv="x-ua-compatible" content="IE=10"/>^,
    ^<title>Medication History Comparison</title>^,
    ^<style>^,
    ^body{font-family:Arial,sans-serif;font-size:12px;width:1080px;margin:auto;background:white;padding-bottom:24px;}^,
    ^.header{font-size:16px;color:^, h, ^EDEDED;background-color:^, h, ^0D66A1;text-align:center;padding:10px;}^,
    ^.patientLine{padding:8px 12px;font-size:13px;}^,
    ^.section{margin:8px 12px 16px 12px;}^,
    ^.sectionTitle{font-size:14px;font-weight:bold;color:^, h, ^EDEDED;background-color:^, h, ^007BBD;padding:6px 8px;overflow:hidden;}^,
    ^.recentMark{font-weight:bold;color:^, h, ^EDEDED;}^,
    ^.meta{padding:4px 8px 8px 8px;color:^, h, ^333;}^,
    ^.histTable{width:100%;border-collapse:collapse;}^,
    ^.histTable th{background-color:^, h, ^eeeeee;text-align:left;padding:4px 6px;border:1px solid ^, h, ^cccccc;}^,
    ^.histTable td{padding:4px 6px;border:1px solid ^, h, ^cccccc;vertical-align:top;}^,
    ^.emptyMsg{color:^, h, ^666;font-style:italic;}^,
    ^.discAdded{background-color:^, h, ^c6efce;}^,
    ^.discRemoved{background-color:^, h, ^ffd8a8;}^,
    ^.discOnly{background-color:^, h, ^fff3cd;}^,
    ^.discDiff{background-color:^, h, ^f8d0d0;}^,
    ^.legend{padding:4px 12px 8px 12px;font-size:11px;color:^, h, ^333;}^,
    ^.legend span{display:inline-block;padding:2px 8px;margin-right:12px;border:1px solid ^, h, ^cccccc;}^,
    ^.tabBar{margin:4px 12px 0 12px;border-bottom:2px solid ^, h, ^007BBD;}^,
    ^.tab{display:inline-block;padding:6px 14px;margin-right:4px;cursor:pointer;font-weight:bold;^,
    ^color:^, h, ^0D66A1;background-color:^, h, ^e6eef5;border:1px solid ^, h, ^cccccc;border-bottom:none;}^,
    ^.tabOn{color:^, h, ^EDEDED;background-color:^, h, ^007BBD;border-color:^, h, ^007BBD;}^,
    ^.ackStatus{padding:8px;margin:4px 0 8px 0;border:1px solid ^, h, ^cccccc;font-size:13px;}^,
    ^.ackOk{background-color:^, h, ^c6efce;}^,
    ^.ackNo{background-color:^, h, ^fff3cd;}^,
    ^.ackClosed td{color:^, h, ^777777;}^,
    ^.ackPending td{background-color:^, h, ^fff3cd;}^,
    ^.ackNewest{font-weight:bold;color:^, h, ^1a7f37;}^,
    ^</style></head><body>^,
    ^<div class="header">Medication History Comparison</div>^,
    ^<div id="patientLine" class="patientLine">^, patientLineHtml, ^</div>^,
    ^<div class="tabBar"><span id="tabHist" class="tab tabOn" onclick="showTab('hist')">Medication History Comparison</span>^,
    ^<span id="tabAck" class="tab" onclick="showTab('ack')">Medication History Acknowledgements</span></div>^,
    ^<div id="histPane">^,
    ^<div id="legendDiv" class="legend"></div>^,
    ^<div class="section"><div id="pharmTitle" class="sectionTitle">^, pharmTitleHtml, ^</div>^,
    ^<div id="pharmMeta" class="meta"></div><div id="pharmDiv"></div></div>^,
    ^<div class="section"><div id="nurseTitle" class="sectionTitle">^, nurseTitleHtml, ^</div>^,
    ^<div id="nurseMeta" class="meta"></div><div id="nurseDiv"></div></div>^,
    ^</div>^,
    ^<div id="ackPane" style="display:none;">^,
    ^<div class="section"><div class="sectionTitle">Medication History Acknowledgements</div>^,
    ^<div id="ackSummary" class="meta"></div><div id="ackFilter" class="meta"></div><div id="ackDiv"></div></div>^,
    ^</div>^,
    ^<script>var list = ^
  ))
end


subroutine (loadOrderComments(snapId=f8)=null)
  set ocmt->cnt = 0
  set stat = alterlist(ocmt->qual, 0)
  set commentSnapId = snapId
  if (commentSnapId > 0.0)
    select into "nl:"
      cmt_line = substring(1, 500, lt.long_text)
    from
      orm_ord_hist_snapshot_comp oohsc
      , order_comment oc
      , long_text lt
    plan oohsc
      where oohsc.snapshot_id = commentSnapId
      and oohsc.order_id > 0.0
    join oc
      where oc.order_id = oohsc.order_id
      and oc.long_text_id > 0.0
    join lt
      where lt.long_text_id = oc.long_text_id
    order by
      oc.order_id
      , oc.comment_dt_tm desc
    head report
      ocmt->cnt = 0
    detail
      piece = trim(cmt_line, 3)
      piece = replace(piece, char(13), " ", 0)
      piece = replace(piece, char(10), " ", 0)
      if (textlen(piece) > 0)
        ocmt->cnt = ocmt->cnt + 1
        if (mod(ocmt->cnt, 10) = 1)
          stat = alterlist(ocmt->qual, ocmt->cnt + 9)
        endif
        ocmt->qual[ocmt->cnt].order_id = oc.order_id
        ocmt->qual[ocmt->cnt].comment_txt = piece
      endif
    foot report
      stat = alterlist(ocmt->qual, ocmt->cnt)
    with time = 30, nocounter, maxcol = 600
  endif
end


subroutine (htmlEsc(s=vc)=vc)
  declare t = vc with protect, noconstant("")
  set t = replace(trim(s, 3), "&", "&amp;", 0)
  set t = replace(t, "<", "&lt;", 0)
  set t = replace(t, ">", "&gt;", 0)
  set t = replace(t, ^"^, "&quot;", 0)
  return(t)
end


subroutine (buildPageTail(null)=vc)
  declare t = vc with protect, noconstant("")
  set t = build2(
    ^;</script>^,
    ^<script>^,
    ^if(typeof list==="undefined"||list==null){list={};}^,
    ^if(list.MH!=null){list=list.MH;}else if(list.mh!=null){list=list.mh;}^,
    ^function el(id){return document.getElementById(id);}^,
    ^function txt(v){if(v==null||typeof v==="undefined"){return "";}return String(v);}^,
    ^function esc(v){return txt(v).replace(/&/g,"&amp;").replace(new RegExp("<","g"),"&lt;").replace(new RegExp(">","g"),"&gt;").replace(/"/g,"&quot;");}^,
    ^function colVal(col,i){if(col==null||typeof col==="undefined"){return "";}if(col instanceof Array){if(i<col.length){return col[i];}return "";}return col;}^,
    ^function asOrders(v,cnt){var n=parseInt(cnt,10);var out=[];var i;var k;var row;^,
    ^if(!(n>0)||v==null||typeof v==="undefined"){return [];}if(v instanceof Array){return v;}^,
    ^if(v.snapshotMed instanceof Array||v.clinicalLine instanceof Array){for(i=0;i<n;i++){row={};^,
    ^row.orderLastUpd=colVal(v.orderLastUpd,i);row.snapshotMed=colVal(v.snapshotMed,i);^,
    ^row.clinicalLine=colVal(v.clinicalLine,i);row.venueType=colVal(v.venueType,i);^,
    ^row.complianceStatus=colVal(v.complianceStatus,i);row.orderComment=colVal(v.orderComment,i);out.push(row);}return out;}^,
    ^if(typeof v.orderLastUpd!=="undefined"||typeof v.snapshotMed!=="undefined"||typeof v.orderComment!=="undefined"){return [v];}^,
    ^for(i=0;i<n;i++){if(typeof v[i]!=="undefined"){out.push(v[i]);}else if(typeof v[i+1]!=="undefined"){out.push(v[i+1]);}}^,
    ^if(out.length>0){return out;}for(k in v){if(v.hasOwnProperty(k)&&v[k]!=null&&typeof v[k]==="object"){out.push(v[k]);}}return out;}^,
    ^function norm(s){s=txt(s);var a=0;var b=s.length;var out="";var sp=0;var ch="";^,
    ^while(a<b&&s.charAt(a)===" "){a=a+1;}while(b>a&&s.charAt(b-1)===" "){b=b-1;}^,
    ^while(a<b){ch=s.charAt(a);if(ch===" "){if(sp===0){out=out+" ";sp=1;}}else{out=out+ch;sp=0;}a=a+1;}return out.toUpperCase();}^,
    ^function medKey(item){var k=norm(item.snapshotMed);if(k===""){return "(no mnemonic)";}return k;}^,
    ^function indexByMed(orders){var map={};var i;var k;var item;if(!orders){return map;}^,
    ^for(i=0;i<orders.length;i++){item=orders[i];k=medKey(item);if(!map[k]){map[k]=[];}map[k].push(item);}return map;}^
  )
  /* Red (discDiff) compares only dose, route, frequency, and PRN vs scheduled parsed from the sig.
     Sig = clinical display line split on ", ": [0] dose, [1] route, [2] frequency, [3+] PRN / dispense / pharmacy text.
     Dose: first strength (mg/g/mcg converted to mg, units/IntlUnit) wins; tab/cap count only used when no strength.
     Frequency: converted to doses per week (BID = every 12 hrs, Daily = every morning, weekday name = weekly). */
  set t = build2(t,
    ^function wordsOf(s){var a=norm(s).split(" ");var out=[];var i;for(i=0;i<a.length;i++){if(a[i]!==""){out.push(a[i]);}}return out;}^,
    ^function isNum(w){var i;var c;var d=0;if(!w){return false;}for(i=0;i<w.length;i++){c=w.charAt(i);^,
    ^if("0123456789".indexOf(c)>=0){d=1;}else if(c!=="."&&c!==","){return false;}}return d===1;}^,
    ^function toNum(w){return parseFloat(String(w).split(",").join(""));}^,
    ^function fmtNum(v){return String(Math.round(v*10000)/10000);}^,
    ^var MASSU={MG:1,MILLIGRAM:1,MILLIGRAMS:1,G:1000,GM:1000,GRAM:1000,GRAMS:1000,MCG:0.001,MICROGRAM:0.001,MICROGRAMS:0.001};^,
    ^var UNITU={UNIT:1,UNITS:1,IU:1,INTLUNIT:1,INTLUNITS:1};^,
    ^var FORMU={TAB:"TAB",TABS:"TAB",TABLET:"TAB",TABLETS:"TAB",CAP:"CAP",CAPS:"CAP",CAPSULE:"CAP",CAPSULES:"CAP",^,
    ^PACKET:"PACKET",PACKETS:"PACKET",ML:"ML",PUFF:"PUFF",PUFFS:"PUFF",DROP:"DROP",DROPS:"DROP",SPRAY:"SPRAY",SPRAYS:"SPRAY",^,
    ^PATCH:"PATCH",PATCHES:"PATCH",APPLICATION:"APPL",APPLICATIONS:"APPL",SUPP:"SUPP",SUPPOSITORY:"SUPP",EA:"EA",EACH:"EA",^,
    ^VIAL:"VIAL",SYRINGE:"SYRINGE",PEN:"PEN",INHALATION:"INH",INHALATIONS:"INH",LOZENGE:"LOZENGE",TROCHE:"TROCHE",^,
    ^CAPFUL:"CAPFUL",SCOOP:"SCOOP",TSP:"TSP",TBSP:"TBSP"};^,
    ^function doseKey(d){var w=wordsOf(d);var i;var u;var q;var strength="";var vol="";^,
    ^for(i=0;i+1<w.length;i++){if(isNum(w[i])){u=w[i+1];q=toNum(w[i]);^,
    ^if(MASSU[u]){if(strength===""){strength="MG:"+fmtNum(q*MASSU[u]);}}^,
    ^else if(UNITU[u]){if(strength===""){strength="UNIT:"+fmtNum(q);}}^,
    ^else if(FORMU[u]){if(vol===""){vol=FORMU[u]+":"+fmtNum(q);}}^,
    ^else if(strength===""){strength=u+":"+fmtNum(q);}}}^,
    ^if(strength!==""){return "S="+strength;}if(vol!==""){return "V="+vol;}return "T="+w.join(" ");}^,
    ^var ROUTEA={PO:"ORAL","BY MOUTH":"ORAL",CHEWED:"ORAL",SUBQ:"SUBCUTANEOUS",SUBCUT:"SUBCUTANEOUS",SQ:"SUBCUTANEOUS",^,
    ^SC:"SUBCUTANEOUS",INTRAVENOUS:"IV",INTRAMUSCULAR:"IM",SL:"SUBLINGUAL",TOP:"TOPICAL",INH:"INHALATION",INHALED:"INHALATION",PR:"RECTAL"};^,
    ^function routeKey(r){var k=norm(r);if(ROUTEA[k]){return ROUTEA[k];}return k;}^,
    ^var FREQA={DAILY:7,"ONCE DAILY":7,"ONCE A DAY":7,"EVERY DAY":7,QD:7,QDAY:7,"EVERY MORNING":7,QAM:7,"EVERY EVENING":7,QPM:7,^,
    ^"EVERY NIGHT":7,NIGHTLY:7,"AT BEDTIME":7,QHS:7,HS:7,BID:14,"TWICE DAILY":14,"TWICE A DAY":14,^,
    ^TID:21,"THREE TIMES DAILY":21,"THREE TIMES A DAY":21,AC:21,PC:21,"WITH MEALS":21,"BEFORE MEALS":21,^,
    ^QID:28,"FOUR TIMES DAILY":28,"FOUR TIMES A DAY":28,ACHS:28,"AC AND HS":28,^,
    ^"WITH MEALS AND AT BEDTIME":28,"BEFORE MEALS AND AT BEDTIME":28,^,
    ^QOD:3.5,"EVERY OTHER DAY":3.5,WEEKLY:1,"ONCE A WEEK":1,"ONCE WEEKLY":1,"EVERY WEEK":1,QWEEK:1,QWK:1,^,
    ^"TWICE A WEEK":2,"TWICE WEEKLY":2,MONTHLY:0.23,"EVERY MONTH":0.23,"ONCE A MONTH":0.23};^,
    ^var WEEKDAYS=["MONDAY","TUESDAY","WEDNESDAY","THURSDAY","FRIDAY","SATURDAY","SUNDAY",^,
    ^"MON","TUE","TUES","WED","THU","THUR","THURS","FRI","SAT","SUN"];^,
    ^function freqKey(f){var s=norm(f);var p=s.indexOf("(");var w;var out=[];var i;var n;var u;var days=0;var other=0;^,
    ^if(p>0){s=s.substring(0,p);}s=s.split("/").join(" ").split("-").join(" ");w=wordsOf(s);^,
    ^for(i=0;i<w.length;i++){if(w[i]!=="PRN"&&w[i]!=="INT"){out.push(w[i]);}}w=out;s=w.join(" ");if(s===""){return "";}^,
    ^if(typeof FREQA[s]==="number"){return fmtNum(FREQA[s]);}^,
    ^if(w[0]==="EVERY"&&w.length>=3&&isNum(w[1])&&toNum(w[1])>0){n=toNum(w[1]);u=w[2];^,
    ^if(u.indexOf("HR")===0||u.indexOf("HOUR")===0){return fmtNum(168/n);}if(u.indexOf("DAY")===0){return fmtNum(7/n);}^,
    ^if(u.indexOf("WEEK")===0||u.indexOf("WK")===0){return fmtNum(1/n);}if(u.indexOf("MIN")===0){return fmtNum(10080/n);}}^,
    ^if(w.length===1&&w[0].charAt(0)==="Q"&&w[0].length>2){u=w[0].substring(1);^,
    ^if(u.substring(u.length-2)==="HR"){u=u.substring(0,u.length-2);}else if(u.charAt(u.length-1)==="H"){u=u.substring(0,u.length-1);}^,
    ^if(isNum(u)&&toNum(u)>0){return fmtNum(168/toNum(u));}}^,
    ^if(w.length>=3&&isNum(w[0])&&w[1]==="TIMES"){n=toNum(w[0]);u=w[w.length-1];^,
    ^if(u==="DAY"||u==="DAILY"){return fmtNum(7*n);}if(u==="WEEK"||u==="WEEKLY"){return fmtNum(n);}}^,
    ^for(i=0;i<w.length;i++){if(WEEKDAYS.indexOf(w[i])>=0){days=days+1;}^,
    ^else if(w[i]!=="AND"&&w[i]!=="EVERY"&&w[i]!=="ON"){other=1;}}if(days>0&&other===0){return fmtNum(days);}^,
    ^for(i=w.length;i>=1;i--){u=w.slice(0,i).join(" ");if(typeof FREQA[u]==="number"){return fmtNum(FREQA[u]);}}^,
    ^return "RAW:"+s;}^,
    ^function isPrn(t){var i;var s;if(wordsOf(t[2]).indexOf("PRN")>=0){return 1;}for(i=3;i<t.length;i++){s=norm(t[i]);^,
    ^if(s.indexOf("PRN")===0||s.indexOf("AS NEEDED")===0){return 1;}}return 0;}^,
    ^function sigKey(item){var line=txt(item.clinicalLine);var t;if(item.sigKeyCache!=null){return item.sigKeyCache;}^,
    ^t=line.split(", ");if(t.length<3){item.sigKeyCache="RAW:"+norm(line);}^,
    ^else{item.sigKeyCache=doseKey(t[0])+"|"+routeKey(t[1])+"|"+freqKey(t[2])+"|PRN="+isPrn(t);}return item.sigKeyCache;}^,
    ^function inList(rows,item){var i;if(!rows){return false;}for(i=0;i<rows.length;i++){if(rows[i]===item){return true;}}return false;}^,
    ^function hasSig(rows,key){var i;if(!rows){return false;}for(i=0;i<rows.length;i++){if(sigKey(rows[i])===key){return true;}}return false;}^,
    ^function discCls(pharmMap,nurseMap,item){var k=medKey(item);var p=pharmMap[k];var n=nurseMap[k];var pLen=0;var nLen=0;^,
    ^var which=txt(mh.newerHist());var onlyPharm=0;var onlyNurse=0;var other;^,
    ^if(p){pLen=p.length;}if(n){nLen=n.length;}if(nLen===0&&pLen>0){onlyPharm=1;}if(pLen===0&&nLen>0){onlyNurse=1;}^,
    ^if(onlyPharm===1||onlyNurse===1){if(which==="PHARM"){if(onlyPharm===1){return "discAdded";}return "discRemoved";}^,
    ^if(which==="NURSE"){if(onlyNurse===1){return "discAdded";}return "discRemoved";}return "discOnly";}^,
    ^if(inList(p,item)){other=n;}else{other=p;}if(!hasSig(other,sigKey(item))){return "discDiff";}return "";}^
  )
  set t = build2(t,
    ^function histLine(histDate,performedBy,performedPosition){var line=[];^,
    ^if(txt(histDate)!==""){line.push(esc(histDate));}^,
    ^if(txt(performedBy)!==""||txt(performedPosition)!==""){line.push(esc(performedBy)+" ("+esc(performedPosition)+")");}^,
    ^return line.join(" — ");}^,
    ^function displayOrders(divId,metaId,orders,histDate,performedBy,performedPosition,emptyMsg,pharmMap,nurseMap){^,
    ^var wrap=el(divId);var meta=el(metaId);var html=[];var item;var i;var cls;var rowClass;^,
    ^var header=histLine(histDate,performedBy,performedPosition);^,
    ^html.push("<table class='histTable'><thead><tr>",^,
    ^"<th>Last Updated Time</th><th>Medication</th><th>Sig</th>",^,
    ^"<th>Venue Type</th><th>Compliance Status</th><th>Order Comment</th></tr></thead><tbody>");^,
    ^if(!orders||orders.length===0){meta.innerHTML=emptyMsg;html.push("<tr><td class='emptyMsg' colspan='6'>",esc(emptyMsg),"</td></tr>");^,
    ^html.push("</tbody></table>");wrap.innerHTML=html.join("");return;}^,
    ^if(header!==""){meta.innerHTML=header;}^,
    ^for(i=0;i<orders.length;i++){item=orders[i];cls=discCls(pharmMap,nurseMap,item);rowClass="";^,
    ^if(cls!==""){rowClass=" class='"+cls+"'";}^,
    ^html.push("<tr",rowClass,">","<td>",esc(item.orderLastUpd),"</td>","<td>",esc(item.snapshotMed),"</td>",^,
    ^"<td>",esc(item.clinicalLine),"</td>","<td>",esc(item.venueType),"</td>","<td>",esc(item.complianceStatus),"</td>","<td>",esc(item.orderComment),"</td>","</tr>");}^,
    ^html.push("</tbody></table>");wrap.innerHTML=html.join("");}^,
    ^function setHistBanners(){var which=txt(mh.newerHist());var p=el("pharmTitle");var n=el("nurseTitle");^,
    ^var mark=" <span class='recentMark'>(More Recent)</span>";var same=" <span class='recentMark'>Same time</span>";^,
    ^if(!p||!n){return;}p.innerHTML="Pharmacy medication history";n.innerHTML="Nonpharmacy medication history";^,
    ^if(which==="PHARM"){p.innerHTML="Pharmacy medication history"+mark;}^,
    ^else if(which==="NURSE"){n.innerHTML="Nonpharmacy medication history"+mark;}^,
    ^else if(which==="SAME"){p.innerHTML="Pharmacy medication history"+same;n.innerHTML="Nonpharmacy medication history"+same;}}^,
    ^function loadMedHist(){var nameFin;var pharmOrders;var nurseOrders;var pharmMap;var nurseMap;var legend;^,
    ^if(typeof mh==="undefined"||mh==null){return;}nameFin=[];^,
    ^if(txt(mh.patientName())!==""){nameFin.push("<b>PATIENT NAME:</b> "+esc(mh.patientName()));}^,
    ^if(txt(mh.fin())!==""){nameFin.push("<b>FIN:</b> "+esc(mh.fin()));}^,
    ^if(nameFin.length>0){el("patientLine").innerHTML=nameFin.join("&nbsp;&nbsp;");}^,
    ^setHistBanners();^,
    ^pharmOrders=mh.pharmOrders();nurseOrders=mh.nurseOrders();pharmMap=indexByMed(pharmOrders);nurseMap=indexByMed(nurseOrders);^,
    ^displayOrders("pharmDiv","pharmMeta",pharmOrders,mh.pharmHistDate(),mh.pharmPerformedBy(),mh.pharmPerformedPosition(),^,
    ^"No PharmNet medication history found.",pharmMap,nurseMap);^,
    ^displayOrders("nurseDiv","nurseMeta",nurseOrders,mh.nurseHistDate(),mh.nursePerformedBy(),mh.nursePerformedPosition(),^,
    ^"No Nurse medication history found.",pharmMap,nurseMap);^,
    ^legend=el("legendDiv");if(legend){legend.innerHTML="<span class='discAdded'>Green: added on the more recent history</span><span class='discRemoved'>Orange: removed (only on the older history)</span><span class='discDiff'>Red: same medication, different dose, route, frequency, or PRN status</span>";}}^,
    ^var mh=function(){return {^,
    ^patientName:function(){return list.patientName;},fin:function(){return list.fin;},^,
    ^pharmHistDate:function(){return list.pharmHistDate;},pharmPerformedBy:function(){return list.pharmPerformedBy;},^,
    ^pharmPerformedPosition:function(){return list.pharmPerformedPosition;},pharmCount:function(){return list.pharmCount;},^,
    ^pharmOrders:function(){return asOrders(list.pharmOrders,list.pharmCount);},^,
    ^nurseHistDate:function(){return list.nurseHistDate;},nursePerformedBy:function(){return list.nursePerformedBy;},^,
    ^nursePerformedPosition:function(){return list.nursePerformedPosition;},nurseCount:function(){return list.nurseCount;},^,
    ^nurseOrders:function(){return asOrders(list.nurseOrders,list.nurseCount);},^,
    ^newerHist:function(){return list.newerHist;}}; }();^,
    ^loadMedHist();^,
    ^</script>^
  )
  return(t)
end


/* Acknowledgments tab script, printed on its own row after the tail (keeps each print under
   maxcol). Uses el / txt / esc / colVal and list from the earlier script. */
subroutine (buildAckPart(null)=vc)
  declare t = vc with protect, noconstant("")
  set t = build2(
    ^<script>^,
    ^var ackShowClosed=false;^,
    ^function rowsOf(v,cnt,probe){var n=parseInt(cnt,10);var out=[];var i;var k;var row;^,
    ^if(!(n>0)||v==null||typeof v==="undefined"){return [];}if(v instanceof Array){return v;}^,
    ^if(v[probe] instanceof Array){for(i=0;i<n;i++){row={};for(k in v){if(v.hasOwnProperty(k)){row[k]=colVal(v[k],i);}}out.push(row);}return out;}^,
    ^if(typeof v[probe]!=="undefined"){return [v];}^,
    ^for(k in v){if(v.hasOwnProperty(k)&&v[k]!=null&&typeof v[k]==="object"){out.push(v[k]);}}return out;}^,
    ^function showTab(which){var h=el("histPane");var a=el("ackPane");var th=el("tabHist");var ta=el("tabAck");^,
    ^if(!h||!a||!th||!ta){return;}var ack=(which==="ack");h.style.display=ack?"none":"block";a.style.display=ack?"block":"none";^,
    ^th.className=ack?"tab":"tab tabOn";ta.className=ack?"tab tabOn":"tab";}^,
    ^function whoText(name,pos){var s=esc(name);if(s===""){s="(unknown user)";}if(txt(pos)!==""){s=s+" ("+esc(pos)+")";}return s;}^,
    ^function outcomeText(e){var o=txt(e.outcome);if(o==="ACK"){return "Acknowledged";}^,
    ^if(o==="CLOSED"){return "Closed without acknowledging";}return "Other (action flag "+esc(e.actionFlag)+")";}^,
    ^function histText(e){var s;if(txt(e.histDate)===""){if(txt(e.outcome)==="ACK"){return "<span class='emptyMsg'>Not recorded</span>";}return "";}^,
    ^s=esc(e.histDate)+" by "+whoText(e.histBy,e.histPosition);^,
    ^if(parseInt(e.histNewest,10)===1){s=s+" <span class='ackNewest'>(newest history)</span>";}return s;}^,
    ^function ackSummary(events){var i;var e;var first=null;var lastAck=null;var hist;^,
    ^if(txt(list.newestHistDate)===""){return "<div class='ackStatus ackNo'>No medication history has been documented on this encounter.</div>";}^,
    ^hist=esc(list.newestHistDate)+" by "+whoText(list.newestHistBy,list.newestHistPosition);^,
    ^for(i=0;i<events.length;i++){e=events[i];if(txt(e.outcome)==="ACK"){if(lastAck===null){lastAck=e;}^,
    ^if(parseInt(e.histNewest,10)===1){first=e;}}}^,
    ^if(first!==null){return "<div class='ackStatus ackOk'>The newest medication history ("+hist+") was acknowledged by "+^,
    ^whoText(first.prsnlName,first.prsnlPosition)+" on "+esc(first.eventDt)+".</div>";}^,
    ^if(lastAck!==null){return "<div class='ackStatus ackNo'>The newest medication history ("+hist+") has not been acknowledged. "+^,
    ^"The last acknowledgment was by "+whoText(lastAck.prsnlName,lastAck.prsnlPosition)+" on "+esc(lastAck.eventDt)+", for an older history.</div>";}^,
    ^return "<div class='ackStatus ackNo'>The newest medication history ("+hist+") has not been acknowledged. "+^,
    ^"No one has acknowledged this alert on this encounter.</div>";}^,
    ^function newestAcked(events){var i;for(i=0;i<events.length;i++){^,
    ^if(txt(events[i].outcome)==="ACK"&&parseInt(events[i].histNewest,10)===1){return true;}}return false;}^,
    ^function drawAcks(){var events=rowsOf(list.ackEvents,list.eventCount,"eventDt");var html=[];var i;var e;var shown=0;^,
    ^var closed=parseInt(list.closeCount,10)||0;var cls;^,
    ^el("ackSummary").innerHTML=ackSummary(events);^,
    ^if(closed>0){el("ackFilter").innerHTML="<label><input type='checkbox' onclick='ackShowClosed=this.checked;drawAcks();'"+^,
    ^(ackShowClosed?" checked='checked'":"")+"/> Also show the "+closed+" time"+(closed===1?"":"s")+^,
    ^" the alert was closed without acknowledging</label>";}else{el("ackFilter").innerHTML="";}^,
    ^html.push("<table class='histTable'><thead><tr><th>Date/Time</th><th>User (position)</th><th>Outcome</th>",^,
    ^"<th>Medication history reviewed</th></tr></thead><tbody>");^,
    ^if(txt(list.newestHistDate)!==""&&!newestAcked(events)){shown=shown+1;^,
    ^html.push("<tr class='ackPending'><td></td><td></td><td><b>Not yet acknowledged</b></td><td>",esc(list.newestHistDate),^,
    ^" by ",whoText(list.newestHistBy,list.newestHistPosition)," <span class='ackNewest'>(newest history)</span></td></tr>");}^,
    ^for(i=0;i<events.length;i++){e=events[i];if(txt(e.outcome)==="CLOSED"&&!ackShowClosed){continue;}shown=shown+1;^,
    ^cls=(txt(e.outcome)==="CLOSED")?" class='ackClosed'":"";^,
    ^html.push("<tr",cls,"><td>",esc(e.eventDt),"</td><td>",whoText(e.prsnlName,e.prsnlPosition),"</td><td>",outcomeText(e),^,
    ^"</td><td>",histText(e),"</td></tr>");}^,
    ^if(shown===0){html.push("<tr><td class='emptyMsg' colspan='4'>No acknowledgments of this alert on this encounter.</td></tr>");}^,
    ^html.push("</tbody></table>");el("ackDiv").innerHTML=html.join("");}^,
    ^try{drawAcks();}catch(err){if(el("ackDiv")){el("ackDiv").innerHTML="Could not show the acknowledgments: "+esc(err.message);}}^,
    ^</script></body></html>^
  )
  return(t)
end


end
go
/*
 * One page, two labeled sections:
 *   Report 1 - Patients with an active GI tube dynamic label, and the route
 *              of administration on each active pharmacy order
 *              (logic from pha_gtube_route_rpt)
 *   Report 2 - Active pharmacy orders with a G / OG / NG Tube route on
 *              patients with NO active GI tube dynamic label
 *              (logic from pha_tube_route_no_label_rpt)
 *
 * PrefMaint (Organizer level, Discern Report view):
 *   VIEW_CAPTION = G-Tube Route Review
 *   REPORT_NAME  = pha_gtube_combined_rpt:group1
 *   REPORT_PARAM = "MINE"
 *
 * Test in DVDev / CCL first:
 *   pha_gtube_combined_rpt:group1 "MINE" go
 *
 * Output is HTML. Each table row is a complete element and rows are packed
 * into chunks under 30000 characters, so a row break never splits a tag.
*/
drop program pha_gtube_combined_rpt:group1 go
create program pha_gtube_combined_rpt:group1

prompt
  "Output to File/Printer/MINE" = "MINE"
with OUTDEV


free record rpt
record rpt (
  1 a_cnt = i4
  1 a_rows [*]
    2 unit = vc
    2 room = vc
    2 name = vc
    2 fin = vc
    2 label = vc
    2 med = vc
    2 route = vc
    2 status = vc
  1 b_cnt = i4
  1 b_rows [*]
    2 unit = vc
    2 room = vc
    2 name = vc
    2 fin = vc
    2 med = vc
    2 route = vc
    2 status = vc
    2 ordered = vc
)

free record pg
record pg (
  1 cnt = i4
  1 chunks [*]
    2 txt = vc
)

declare maxRows = i4 with constant(1000)
declare i = i4 with noconstant(0)
declare runDtTm = vc with noconstant("")
declare capNote = vc with noconstant("")
declare rowHtml = vc with noconstant("")
declare cellTxt = vc with noconstant("")

set runDtTm = format(cnvtdatetime(curdate, curtime3), "MM/DD/YYYY HH:MM;;D")


/* ---------- Report 1: tube label patients and their med routes ---------- */
select distinct into "nl:"
	FIN = EA.ALIAS
	, E_LOC_NURSE_UNIT_DISP = UAR_GET_CODE_DISPLAY(E.LOC_NURSE_UNIT_CD)
	, E_LOC_ROOM_DISP = UAR_GET_CODE_DISPLAY(E.LOC_ROOM_CD)
	, P.NAME_FULL_FORMATTED
	, C.LABEL_NAME
	, OD.OE_FIELD_DISPLAY_VALUE
	, O.ORDER_MNEMONIC
	, O_ORDER_STATUS_DISP = UAR_GET_CODE_DISPLAY(O.ORDER_STATUS_CD)

from
	CE_DYNAMIC_LABEL   C
	, PERSON   P
	, ENCOUNTER   E
	, ENCNTR_ALIAS   EA
	, ORDERS   O
	, ORDER_DETAIL   OD

plan C
where C.LABEL_STATUS_CD = 4374162
  and (C.LABEL_NAME IN ("*G-tube*","*(NG/OG*","*Abdominal wall*")
       or C.LABEL_NAME IN ("*nteral*","*Gastro *","*Percutaneous*"))
  and C.VALID_UNTIL_DT_TM > CNVTDATETIME(CURDATE,CURTIME3)

join P
where P.PERSON_ID = C.PERSON_ID

join E
where E.PERSON_ID = C.PERSON_ID
  and E.ACTIVE_IND = 1
  and E.ENCNTR_TYPE_CD = 309308
  and E.ENCNTR_STATUS_CD = 854

join EA
where EA.ENCNTR_ID = E.ENCNTR_ID
  and EA.ALIAS_POOL_CD = 38741899
  and EA.ACTIVE_IND = 1
  and EA.END_EFFECTIVE_DT_TM > CNVTDATETIME(CURDATE,CURTIME3)

join O
where O.PERSON_ID = C.PERSON_ID
  and O.ORDER_STATUS_CD = 2550.00
  and O.CATALOG_TYPE_CD = 2516
  and O.ACTIVE_STATUS_CD = 188
  and O.ORIG_ORD_AS_FLAG = 0

join OD
where OD.ORDER_ID = O.ORDER_ID
  and OD.OE_FIELD_ID = 12711
  and (OD.OE_FIELD_DISPLAY_VALUE IN ("*Tube*","*Oral*","*TUBE*")
       or OD.OE_FIELD_DISPLAY_VALUE = "*Chew*")
  and OD.ACTION_SEQUENCE = (
      select max(OD_SUB.ACTION_SEQUENCE)
      from ORDER_DETAIL OD_SUB
      where OD_SUB.ORDER_ID = OD.ORDER_ID
        and OD_SUB.OE_FIELD_ID = OD.OE_FIELD_ID
  )

order by
	E_LOC_ROOM_DISP
	, E_LOC_NURSE_UNIT_DISP
	, P.NAME_FULL_FORMATTED
	, O.ORDER_MNEMONIC

detail
  rpt->a_cnt = rpt->a_cnt + 1
  if (mod(rpt->a_cnt, 50) = 1)
    stat = alterlist(rpt->a_rows, rpt->a_cnt + 49)
  endif
  rpt->a_rows[rpt->a_cnt].unit = E_LOC_NURSE_UNIT_DISP
  rpt->a_rows[rpt->a_cnt].room = E_LOC_ROOM_DISP
  rpt->a_rows[rpt->a_cnt].name = P.NAME_FULL_FORMATTED
  rpt->a_rows[rpt->a_cnt].fin = FIN
  rpt->a_rows[rpt->a_cnt].label = C.LABEL_NAME
  rpt->a_rows[rpt->a_cnt].med = O.ORDER_MNEMONIC
  rpt->a_rows[rpt->a_cnt].route = OD.OE_FIELD_DISPLAY_VALUE
  rpt->a_rows[rpt->a_cnt].status = O_ORDER_STATUS_DISP
foot report
  stat = alterlist(rpt->a_rows, rpt->a_cnt)
with maxrec = 1000, nocounter, time = 10


/* ---------- Report 2: tube route orders, no tube label ---------- */
select distinct into "nl:"
	FIN = EA.ALIAS
	, E_LOC_NURSE_UNIT_DISP = UAR_GET_CODE_DISPLAY(E.LOC_NURSE_UNIT_CD)
	, E_LOC_ROOM_DISP = UAR_GET_CODE_DISPLAY(E.LOC_ROOM_CD)
	, P.NAME_FULL_FORMATTED
	, O.ORDER_MNEMONIC
	, ROUTE = OD.OE_FIELD_DISPLAY_VALUE
	, O_ORDER_STATUS_DISP = UAR_GET_CODE_DISPLAY(O.ORDER_STATUS_CD)
	, ORDERED = FORMAT(O.ORIG_ORDER_DT_TM, "MM/DD/YY HH:MM;;D")

from
	ENCOUNTER   E
	, PERSON   P
	, ENCNTR_ALIAS   EA
	, ORDERS   O
	, ORDER_DETAIL   OD

plan E
where E.ACTIVE_IND = 1
  and E.ENCNTR_TYPE_CD = 309308
  and E.ENCNTR_STATUS_CD = 854

join P
where P.PERSON_ID = E.PERSON_ID

join EA
where EA.ENCNTR_ID = E.ENCNTR_ID
  and EA.ALIAS_POOL_CD = 38741899
  and EA.ACTIVE_IND = 1
  and EA.END_EFFECTIVE_DT_TM > CNVTDATETIME(CURDATE,CURTIME3)

join O
where O.ENCNTR_ID = E.ENCNTR_ID
  and O.ORDER_STATUS_CD = 2550.00
  and O.CATALOG_TYPE_CD = 2516
  and O.ACTIVE_STATUS_CD = 188
  and O.ORIG_ORD_AS_FLAG = 0

join OD
where OD.ORDER_ID = O.ORDER_ID
  and OD.OE_FIELD_ID = 12711
  /* G Tube / OG Tube / NG Tube (wildcard also catches variants like "Per G Tube") */
  and (   CNVTUPPER(OD.OE_FIELD_DISPLAY_VALUE) = "*G TUBE*"
       or CNVTUPPER(OD.OE_FIELD_DISPLAY_VALUE) = "*G-TUBE*" )
  and OD.ACTION_SEQUENCE = (
	select max(OD_SUB.ACTION_SEQUENCE)
	from ORDER_DETAIL OD_SUB
	where OD_SUB.ORDER_ID = OD.ORDER_ID
	  and OD_SUB.OE_FIELD_ID = OD.OE_FIELD_ID )

/* Exclude patients who DO have an active tube label (same label criteria as Report 1) */
and not exists (
	select C.PERSON_ID
	from CE_DYNAMIC_LABEL C
	where C.PERSON_ID = E.PERSON_ID
	  and C.LABEL_STATUS_CD = 4374162
	  and C.VALID_UNTIL_DT_TM > CNVTDATETIME(CURDATE,CURTIME3)
	  and (   C.LABEL_NAME = "*G-tube*"
	       or C.LABEL_NAME = "*(NG/OG*"
	       or C.LABEL_NAME = "*Abdominal wall*"
	       or C.LABEL_NAME = "*nteral*"
	       or C.LABEL_NAME = "*Gastro *"
	       or C.LABEL_NAME = "*Percutaneous*" ) )

order by
	E_LOC_NURSE_UNIT_DISP
	, E_LOC_ROOM_DISP
	, P.NAME_FULL_FORMATTED
	, O.ORDER_MNEMONIC

detail
  rpt->b_cnt = rpt->b_cnt + 1
  if (mod(rpt->b_cnt, 50) = 1)
    stat = alterlist(rpt->b_rows, rpt->b_cnt + 49)
  endif
  rpt->b_rows[rpt->b_cnt].unit = E_LOC_NURSE_UNIT_DISP
  rpt->b_rows[rpt->b_cnt].room = E_LOC_ROOM_DISP
  rpt->b_rows[rpt->b_cnt].name = P.NAME_FULL_FORMATTED
  rpt->b_rows[rpt->b_cnt].fin = FIN
  rpt->b_rows[rpt->b_cnt].med = O.ORDER_MNEMONIC
  rpt->b_rows[rpt->b_cnt].route = ROUTE
  rpt->b_rows[rpt->b_cnt].status = O_ORDER_STATUS_DISP
  rpt->b_rows[rpt->b_cnt].ordered = ORDERED
foot report
  stat = alterlist(rpt->b_rows, rpt->b_cnt)
with maxrec = 1000, nocounter, time = 30


/* ---------- Build the page (outside any report DETAIL) ---------- */
call addPiece(buildPageHead(null))

/* Report 1 section */
set capNote = ""
if (rpt->a_cnt >= maxRows)
  set capNote = build2(" - showing the first ", trim(cnvtstring(maxRows), 3), " rows")
endif
call addPiece(build2(
  ^<div class="section"><div class="sectionTitle rpt1">^,
  ^Report 1: Patients with a GI Tube Label - Medication Routes^,
  ^<span class="count">^, trim(cnvtstring(rpt->a_cnt), 3), ^ row(s)^, capNote, ^</span></div>^,
  ^<div class="desc">Inpatients with an active G-tube / NG-OG / enteral dynamic label, ^,
  ^and the route on each active pharmacy order.</div>^,
  ^<table class="rptTable"><thead><tr>^,
  ^<th>Unit</th><th>Room</th><th>Patient</th><th>FIN</th><th>Tube Label</th>^,
  ^<th>Medication</th><th>Route</th><th>Status</th></tr></thead><tbody>^))

if (rpt->a_cnt = 0)
  call addPiece(^<tr><td class="emptyMsg" colspan="8">No patients found.</td></tr>^)
endif
set i = 1
while (i <= rpt->a_cnt)
  set rowHtml = ^<tr>^
  call addCell(rpt->a_rows[i].unit)
  call addCell(rpt->a_rows[i].room)
  call addCell(rpt->a_rows[i].name)
  call addCell(rpt->a_rows[i].fin)
  call addCell(rpt->a_rows[i].label)
  call addCell(rpt->a_rows[i].med)
  call addCell(rpt->a_rows[i].route)
  call addCell(rpt->a_rows[i].status)
  set rowHtml = concat(rowHtml, ^</tr>^)
  call addPiece(rowHtml)
  set i = i + 1
endwhile
call addPiece(^</tbody></table></div>^)

/* Report 2 section */
set capNote = ""
if (rpt->b_cnt >= maxRows)
  set capNote = build2(" - showing the first ", trim(cnvtstring(maxRows), 3), " rows")
endif
call addPiece(build2(
  ^<div class="section"><div class="sectionTitle rpt2">^,
  ^Report 2: Tube Route Orders - No GI Tube Label^,
  ^<span class="count">^, trim(cnvtstring(rpt->b_cnt), 3), ^ row(s)^, capNote, ^</span></div>^,
  ^<div class="desc">Active pharmacy orders with a G / OG / NG Tube route on inpatients ^,
  ^who have no active GI tube dynamic label.</div>^,
  ^<table class="rptTable"><thead><tr>^,
  ^<th>Unit</th><th>Room</th><th>Patient</th><th>FIN</th>^,
  ^<th>Medication</th><th>Route</th><th>Status</th><th>Ordered</th></tr></thead><tbody>^))

if (rpt->b_cnt = 0)
  call addPiece(^<tr><td class="emptyMsg" colspan="8">No orders found.</td></tr>^)
endif
set i = 1
while (i <= rpt->b_cnt)
  set rowHtml = ^<tr>^
  call addCell(rpt->b_rows[i].unit)
  call addCell(rpt->b_rows[i].room)
  call addCell(rpt->b_rows[i].name)
  call addCell(rpt->b_rows[i].fin)
  call addCell(rpt->b_rows[i].med)
  call addCell(rpt->b_rows[i].route)
  call addCell(rpt->b_rows[i].status)
  call addCell(rpt->b_rows[i].ordered)
  set rowHtml = concat(rowHtml, ^</tr>^)
  call addPiece(rowHtml)
  set i = i + 1
endwhile
call addPiece(^</tbody></table></div></body></html>^)


/* ---------- Write the page to $OUTDEV ---------- */
select into $outdev
from (dummyt d with seq = value(pg->cnt))
plan d
detail
  col 0
  call print(pg->chunks[d.seq].txt)
  row +1
with nocounter, noheading, format = variable, maxcol = 32000, maxrow = 500


subroutine (addPiece(s=vc)=null)
  if (pg->cnt = 0)
    set pg->cnt = 1
    set stat = alterlist(pg->chunks, 1)
  elseif ((textlen(pg->chunks[pg->cnt].txt) + textlen(s)) > 30000)
    set pg->cnt = pg->cnt + 1
    set stat = alterlist(pg->chunks, pg->cnt)
  endif
  set pg->chunks[pg->cnt].txt = concat(pg->chunks[pg->cnt].txt, s)
end


/*
 * Appends one escaped <td> to rowHtml. The escaped value goes into a
 * declared vc first: calling htmlEsc() inside one long build2() truncated
 * the whole row at about 80 characters.
*/
subroutine (addCell(v=vc)=null)
  set cellTxt = htmlEsc(v)
  set rowHtml = concat(rowHtml, ^<td>^, cellTxt, ^</td>^)
end


subroutine (htmlEsc(s=vc)=vc)
  declare t = vc with protect, noconstant("")
  set t = replace(trim(s, 3), "&", "&amp;", 0)
  set t = replace(t, "<", "&lt;", 0)
  set t = replace(t, ">", "&gt;", 0)
  set t = replace(t, ^"^, "&quot;", 0)
  return(t)
end


subroutine (buildPageHead(null)=vc)
  /* hex colors use char(35) because the pound sign starts a CCL comment */
  declare h = c1 with protect, constant(char(35))
  return(build2(
    ^<!DOCTYPE html>^,
    ^<html><head>^,
    ^<meta http-equiv="Content-Type" content="text/html; charset=utf-8"/>^,
    ^<meta http-equiv="x-ua-compatible" content="IE=10"/>^,
    ^<title>G-Tube Route Review</title>^,
    ^<style>^,
    ^body{font-family:Arial,sans-serif;font-size:12px;margin:0 12px 24px 12px;background:white;}^,
    ^.header{font-size:16px;color:^, h, ^EDEDED;background-color:^, h, ^0D66A1;text-align:center;padding:10px;}^,
    ^.runLine{padding:6px 0;color:^, h, ^333;}^,
    ^.section{margin:8px 0 20px 0;}^,
    ^.sectionTitle{font-size:14px;font-weight:bold;color:^, h, ^FFFFFF;padding:6px 8px;}^,
    ^.rpt1{background-color:^, h, ^007BBD;}^,
    ^.rpt2{background-color:^, h, ^A15C0D;}^,
    ^.count{float:right;font-weight:normal;}^,
    ^.desc{padding:4px 8px 6px 8px;color:^, h, ^333;font-style:italic;}^,
    ^.rptTable{width:100%;border-collapse:collapse;}^,
    ^.rptTable th{background-color:^, h, ^eeeeee;text-align:left;padding:4px 6px;border:1px solid ^, h, ^cccccc;}^,
    ^.rptTable td{padding:4px 6px;border:1px solid ^, h, ^cccccc;vertical-align:top;}^,
    ^.rptTable tbody tr:nth-child(even){background-color:^, h, ^f7f9fb;}^,
    ^.emptyMsg{color:^, h, ^666;font-style:italic;}^,
    ^</style></head><body>^,
    ^<div class="header">G-Tube Route Review</div>^,
    ^<div class="runLine">Run: ^, runDtTm, ^</div>^
  ))
end


end
go

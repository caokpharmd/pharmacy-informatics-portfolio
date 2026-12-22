drop program pha_auto_med_req:group1 go
create program pha_auto_med_req:group1
/*****************************************************************************
 PHA_MED_CHECK action program (silent pediatric second-check med request).
 Rule build: pha_med_check_rule.md in this folder.

   Evoke   ORDER_EVENT
     E1  EKS_ORDER_LIST_E   any orderable, status Ordered,
                            Catalog Type is listed in Pharmacy
     E2  EKS_DEBUGEKM_E     FullAudit while testing; remove before production
   Logic   INCMED AND AGE
     INCMED  EKS_LOGIC_TRUE
     AGE     EKS_AGE_EVAL_L  less than 18 years, OPT_LINK INCMED
   Action  EKS_EXEC_CCL_A   pha_auto_med_req:group1  "@ORDERID:{INCMED}"
                            OPT_LINK INCMED

 The rule only decides "pediatric pharmacy order". This program decides
 whether to send, and logs why in log_message (FullAudit):

   1. Order id from $1, else link_orderid, else trigger_orderid.
   2. Resolve the parent (template_order_id for child instances). The
      request, review and duplicate checks all use the parent.
   3. Skip inactive / canceled / discontinued / completed / voided /
      deleted orders.
   4. Pharmacist review (ORDER_REVIEW, review_type_flag 3), latest row:
        2 rejected          -> skip (never sends for a rejected order)
        0 not yet reviewed  -> skip (the verify raises its own
                               ORDER_EVENT and the rule runs again)
        anything else, or no pharmacist review row -> continue
      Verified 11/10/2026: Med Manager verify and reject both raise
      ORDER_EVENT (app 380000, EKS_ASYNCH_02) with the review already
      saved. Flags 0 / 1 / 2 match; need_rx_verify_ind is 1 / 0 / 2.
   5. Trigger time: the event this request is for. One request per
      trigger, so a modified order gets a new second check.
        verify         latest review accepted -> its review_dt_tm.
                       Covers the first verify and every re-verify after
                       a PowerChart modify (the modify leaves the review
                       pending, step 4 skips, and the re-verify adds a
                       newer accepted row).
        Med Manager    event app is Med Manager (380000) and the latest
        modify         ORDER_ACTION is MODIFY -> its action_dt_tm, when
                       that is later than the review.
        none           no accepted review and no Med Manager modify ->
                       one request per order, ever.
   6. Duplicate guard: skip if RX_MED_REQUEST has a second-check request
      (REASON_CD) at or after (trigger time - DUP_WINDOW_SEC). This stops
      the second repeat of one event (repeat_count 2, same order) and
      later ORDER_EVENTs that are not a new verify or Med Manager modify
      (nurse actions, status updates, PowerChart modifies that do not
      need re-verify).
   7. execute mp_ph_med_req_main (same backend as the Med Request MPage),
      then read RX_MED_REQUEST back to confirm the new row.

 Requester: the pharmacist on the accepted review (verify), the
 pharmacist on the MODIFY action (Med Manager modify), else
 reqinfo->updt_id.

 Do not insert into RX_MED_REQUEST. Do not COMMIT; Expert owns the
 transaction.

 Reason   code set 21609   2555301795  Second RPh verification (Rx use only)
 Priority code set 4003306 269410895   Pharmacy Use Only (STAT)
 Comment  Pediatric 2nd Check

 DVDev (no Expert context, so pass the id):
   pha_auto_med_req:group1 "<order_id>" go
*****************************************************************************/

declare BUILD_TAG = vc with protect, constant("[build 2026-11-10c]")
declare REASON_CD = f8 with protect, constant(2555301795.0)
declare PRIORITY_CD = f8 with protect, constant(269410895.0)
declare REQUEST_COMMENT = vc with protect, constant("Pediatric 2nd Check")
declare ROUTE_TO_PHARMACY = vc with protect, constant("1")

declare REVIEW_TYPE_PHARMACIST = i2 with protect, constant(3)
declare REVIEW_NOT_REVIEWED = i2 with protect, constant(0)
declare REVIEW_ACCEPTED = i2 with protect, constant(1)
declare REVIEW_REJECTED = i2 with protect, constant(2)
declare APP_MED_MANAGER = i4 with protect, constant(380000)
/* A request made this long before the trigger time still counts as made
   for it (clock skew between nodes). A re-verify within this window of
   the last request does not send again. */
declare DUP_WINDOW_SEC = i4 with protect, constant(60)

declare canceledCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "CANCELED"))
declare discontinuedCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "DISCONTINUED"))
declare completedCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "COMPLETED"))
declare voidedCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "VOIDED"))
declare deletedCd = f8 with protect, constant(uar_get_code_by("MEANING", 6004, "DELETED"))

declare paramTxt = vc with protect, noconstant("")
declare orderId = f8 with protect, noconstant(0.0)
declare parentOrderId = f8 with protect, noconstant(0.0)
declare encntrId = f8 with protect, noconstant(0.0)
declare prsnlId = f8 with protect, noconstant(0.0)
declare catalogDisp = vc with protect, noconstant("")

declare ordFound = i2 with protect, noconstant(0)
declare ordEncntrId = f8 with protect, noconstant(0.0)
declare ordTemplateFlag = i2 with protect, noconstant(0)
declare ordTemplateId = f8 with protect, noconstant(0.0)
declare ordStatusCd = f8 with protect, noconstant(0.0)
declare ordActiveInd = i2 with protect, noconstant(0)
declare ordCatalogCd = f8 with protect, noconstant(0.0)
declare ordNeedRxVerify = i2 with protect, noconstant(0)

declare reviewFound = i2 with protect, noconstant(0)
declare reviewFlag = i2 with protect, noconstant(-1)
declare reviewPrsnlId = f8 with protect, noconstant(0.0)
declare reviewDt = dq8 with protect, noconstant(0.0)

declare actionFound = i2 with protect, noconstant(0)
declare actionSeq = i4 with protect, noconstant(0)
declare actionMean = vc with protect, noconstant("")
declare actionDt = dq8 with protect, noconstant(0.0)
declare actionPrsnlId = f8 with protect, noconstant(0.0)
declare eventApp = i4 with protect, noconstant(0)

declare triggerSrc = vc with protect, noconstant("none")
declare triggerDt = dq8 with protect, noconstant(0.0)
declare guardDt = dq8 with protect, noconstant(0.0)
declare triggerTxt = vc with protect, noconstant("")

declare existingCnt = i4 with protect, noconstant(0)
declare existingTxt = vc with protect, noconstant("")
declare jsonStr = vc with protect, noconstant("")
declare idTxt = vc with protect, noconstant("")

declare idStr(dVal = f8) = vc with protect
subroutine idStr(dVal)
  return (trim(cnvtstring(dVal, 20, 0), 3))
end

declare dtStr(dVal = dq8) = vc with protect
subroutine dtStr(dVal)
  if (dVal <= 0)
    return ("none")
  endif
  return (format(dVal, "mm/dd/yy hh:mm:ss;;d"))
end

declare f8Json(dVal = f8) = vc with protect
subroutine f8Json(dVal)
  return (concat(idStr(dVal), ".0"))
end

/* Loads one ORDERS row into the ord* variables. */
declare loadOrder(dOrderId = f8) = null with protect
subroutine loadOrder(dOrderId)
  set ordFound = 0
  select into "nl:"
  from orders o
  plan o
    where o.order_id = dOrderId
      and o.order_id > 0
  detail
    ordFound = 1
    ordEncntrId = o.encntr_id
    ordTemplateFlag = o.template_order_flag
    ordTemplateId = o.template_order_id
    ordStatusCd = o.order_status_cd
    ordActiveInd = o.active_ind
    ordCatalogCd = o.catalog_cd
    ordNeedRxVerify = o.need_rx_verify_ind
  with nocounter, maxrec = 1
end

set retval = 0
set log_misc1 = ""
set log_message = ""

/* 1. Order id ------------------------------------------------------------ */
set paramTxt = trim(replace(trim($1, 3), char(34), "", 0), 3)
set orderId = cnvtreal(paramTxt)
if (orderId <= 0.0)
  set orderId = validate(link_orderid, 0.0)
endif
if (orderId <= 0.0)
  set orderId = validate(trigger_orderid, 0.0)
endif
if (orderId <= 0.0)
  set log_message = build2("skip no order_id param=", paramTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif

/* 2. Parent order -------------------------------------------------------- */
call loadOrder(orderId)
if (ordFound = 0)
  set log_message = build2("skip order not on ORDERS order=", idStr(orderId),
    " param=", paramTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif

set parentOrderId = orderId
if (ordTemplateFlag = 2 and ordTemplateId > 0.0)
  set parentOrderId = ordTemplateId
  call loadOrder(parentOrderId)
  if (ordFound = 0)
    set log_message = build2("skip parent not on ORDERS parent=", idStr(parentOrderId),
      " order=", idStr(orderId), " ", BUILD_TAG)
    go to EXIT_SCRIPT
  endif
endif

set catalogDisp = trim(uar_get_code_display(ordCatalogCd), 3)
set idTxt = build2(" drug=", catalogDisp, " parent=", idStr(parentOrderId),
  " order=", idStr(orderId),
  " need_rx_verify=", trim(cnvtstring(ordNeedRxVerify), 3))

set encntrId = validate(trigger_encntrid, 0.0)
if (encntrId <= 0.0)
  set encntrId = validate(link_encntrid, 0.0)
endif
if (encntrId <= 0.0)
  set encntrId = ordEncntrId
endif

/* 3. Order state --------------------------------------------------------- */
if (ordActiveInd != 1)
  set log_message = build2("skip inactive order", idTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif
if (ordStatusCd in (canceledCd, discontinuedCd, completedCd, voidedCd, deletedCd))
  set log_message = build2("skip order status ", trim(uar_get_code_display(ordStatusCd), 3),
    idTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif
if (encntrId <= 0.0)
  set log_message = build2("skip no encounter", idTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif

/* 4. Pharmacist review: latest pharmacist row on the parent --------------- */
select into "nl:"
from order_review r
plan r
  where r.order_id = parentOrderId
    and r.review_type_flag = REVIEW_TYPE_PHARMACIST
order by r.order_id, r.action_sequence desc, r.review_sequence desc
head r.order_id
  reviewFound = 1
  reviewFlag = r.reviewed_status_flag
  reviewPrsnlId = r.review_personnel_id
  reviewDt = r.review_dt_tm
with nocounter

if (reviewFound = 1 and reviewFlag = REVIEW_REJECTED)
  set log_message = build2("skip rejected by pharmacist prsnl=", idStr(reviewPrsnlId),
    " at ", dtStr(reviewDt), idTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif
if (reviewFound = 1 and reviewFlag = REVIEW_NOT_REVIEWED)
  set log_message = build2("skip awaiting pharmacist verify", idTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif

/* 5. Trigger time -------------------------------------------------------- */
select into "nl:"
from order_action oa
plan oa
  where oa.order_id = parentOrderId
order by oa.order_id, oa.action_sequence desc
head oa.order_id
  actionFound = 1
  actionSeq = oa.action_sequence
  actionMean = trim(uar_get_code_meaning(oa.action_type_cd), 3)
  actionDt = oa.action_dt_tm
  actionPrsnlId = oa.action_personnel_id
with nocounter

set eventApp = validate(reqinfo->updt_app, 0)

if (reviewFound = 1 and reviewFlag = REVIEW_ACCEPTED)
  set triggerSrc = "verify"
  set triggerDt = reviewDt
  set prsnlId = reviewPrsnlId
endif
if (eventApp = APP_MED_MANAGER and actionFound = 1 and actionMean = "MODIFY"
    and actionDt > triggerDt)
  set triggerSrc = "medmgr modify"
  set triggerDt = actionDt
  set prsnlId = actionPrsnlId
endif
if (prsnlId <= 0.0)
  set prsnlId = validate(reqinfo->updt_id, 0.0)
endif

set triggerTxt = build2(" trigger=", triggerSrc, " at ", dtStr(triggerDt),
  " review_flag=", trim(cnvtstring(reviewFlag), 3), " reviewed ", dtStr(reviewDt),
  " last_action=", actionMean, " seq ", trim(cnvtstring(actionSeq), 3),
  " at ", dtStr(actionDt), " app=", trim(cnvtstring(eventApp), 3))

/* 6. Duplicate guard: a request already made for this trigger ------------ */
if (triggerDt > 0)
  set guardDt = datetimeadd(triggerDt, -(DUP_WINDOW_SEC / 86400.0))
endif

select into "nl:"
from rx_med_request mr
plan mr
  where mr.order_id in (parentOrderId, orderId)
    and mr.request_reason_cd = REASON_CD
    and mr.request_dt_tm >= cnvtdatetime(guardDt)
order by mr.request_dt_tm desc
detail
  existingCnt = existingCnt + 1
  if (existingCnt = 1)
    existingTxt = build2(dtStr(mr.request_dt_tm),
      " status ", trim(uar_get_code_display(mr.rx_status_cd), 3),
      " by prsnl=", idStr(mr.request_prsnl_id))
  endif
with nocounter

if (existingCnt > 0)
  set log_message = build2("skip second check already requested ", existingTxt,
    " count=", trim(cnvtstring(existingCnt), 3), idTxt, triggerTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif

/* 7. Send ---------------------------------------------------------------- */
if (prsnlId <= 0.0)
  set log_message = build2("skip no requester prsnl_id", idTxt, triggerTxt, " ", BUILD_TAG)
  go to EXIT_SCRIPT
endif

set jsonStr = build2(
  '{"create_med_req_request":{',
  '"encounter_id":"', f8Json(encntrId), '",',
  '"request_prsnl_id":"', f8Json(prsnlId), '",',
  '"request_dt_tm":"', format(cnvtdatetime(curdate, curtime3), "dd-mmm-yyyy hh:mm:ss;;d"), '",',
  '"output_device_cd":"0",',
  '"output_format_cd":"0",',
  '"number_of_copies":"0",',
  '"route_to_pharmacy_ind":"', ROUTE_TO_PHARMACY, '",',
  '"med_request_list":[{',
  '"order_id":"', f8Json(parentOrderId), '",',
  '"reason_cd":"', f8Json(REASON_CD), '",',
  '"reason_comment":"', REQUEST_COMMENT, '",',
  '"priority_cd":"', f8Json(PRIORITY_CD), '"',
  "}]}}")

execute mp_ph_med_req_main:dba "nl:", "CREATE_MED_REQUEST", jsonStr

/* Read back: the new request must now fall inside the same guard. */
set existingCnt = 0
select into "nl:"
from rx_med_request mr
plan mr
  where mr.order_id = parentOrderId
    and mr.request_reason_cd = REASON_CD
    and mr.request_dt_tm >= cnvtdatetime(guardDt)
detail
  existingCnt = existingCnt + 1
with nocounter

set log_misc1 = build2("Sent second check request for ", catalogDisp)
if (existingCnt > 0)
  set retval = 100
  set log_message = build2("Sent medication request", idTxt,
    " encntr=", idStr(encntrId), " prsnl=", idStr(prsnlId), triggerTxt,
    " confirmed_rows=", trim(cnvtstring(existingCnt), 3), " ", BUILD_TAG)
else
  set log_message = build2("FAIL request not found after send", idTxt,
    " encntr=", idStr(encntrId), " prsnl=", idStr(prsnlId), triggerTxt,
    " json=", jsonStr, " ", BUILD_TAG)
endif

#EXIT_SCRIPT

end
go

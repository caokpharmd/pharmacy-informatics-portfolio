# Medication history tools

Comparison page live since October 2026. Medication history alert live since December 2026.

## Background
A medication error occurred during the summer of 2026 that launched a focused effort at improving the medication history and reconciliation process hospital-wide. This effort focused on improving accuracy of histories and catching discrepancies between home medications and admission orders. I started working on two electronic solutions to help with this effort.

1. A common issue occurred where a faster but inaccurate medication history was done by non-pharmacy staff, then the admission orders were done based on this inaccurate history before a more accurate pharmacy history was able to be performed. Finding the discrepancies between home medications and admission orders became a tedious and highly error-prone process. This was especially an issue for large home medication lists.

2. The timing caused a second problem. If the pharmacy history was finished after the provider had already done admission reconciliation, the pharmacist was expected to call the provider about each discrepancy. Pharmacy leadership was auditing discrepancies, but these interventions were usually poorly documented.

## 1. Medication history comparison page
Shows the newest pharmacy and non-pharmacy histories with added, removed and changed medications in color. A second tab, added with the alert, lists every acknowledgement: who, when, and which version of the history they saw. The comparison page includes an additional tab that shows if a provider has seen and acknowledged any updates to a medication history. It includes and records information like who saw the alert, at what time, and which history they saw.

![Comparison page](../images/med-history-comparison.png)
![Acknowledgements tab: who reviewed which history, and when](../images/medhx-acknowledgements.png)

## 2. Medication history updates alert
When a provider opens the chart, an alert lists any changes since a physician last reviewed the history: additions, changes, removals and unchanged items. One button records the review and opens admission reconciliation. This requires the physician to review any changes to the medication history and address them on the spot.

![Alert after a history changed since the physician's last review](../images/medhx-alert-changes.png)
![Alert before any physician review](../images/medhx-alert-first.png)

**The alert fires for**
- Hospitalists, for most admitted patients
- Intensivists, only for ICU patients
- Trauma physicians, only for trauma-service patients. A trauma patient in the ICU goes to trauma, not the intensivist.
- Transplant patients, only to the transplant physicians

**Implemented design considerations to prevent alert fatigue.** It doesn't fire when:
- The patient is in the emergency department.
- A physician has already reviewed this version, or did the newest history themselves. One physician's review counts for all of them.
- Discharge reconciliation has started.
- Nothing changed in dose, route, frequency or PRN. Wording differences don't count: "1 g" equals "1,000 mg", and "every 8 hours" equals "three times daily".
- A prescription changed but was started after admission.

All acknowledgements performed on this alert can then be seen by pharmacy staff to ensure that medication histories have been seen and acknowledged by a provider as mentioned in the medication history comparison page.

**Early results.** From December 15 to 18, 29 users recorded 162 reviews across 147 visits. No alert was recorded as closed without a review.

## Code
- [`pha_med_hist_mp.prg`](pha_med_hist_mp.prg): comparison page
- [`pha_medhx_review.prg`](pha_medhx_review.prg) and [`pha_medhx_review.html`](pha_medhx_review.html): alert logic and screen
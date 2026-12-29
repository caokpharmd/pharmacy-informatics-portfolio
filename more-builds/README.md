# More builds

**Alerts and automation**
- **MRSA screening popup:** When a pharmacist verifies vancomycin or linezolid for pneumonia, a popup reminder allows a pharmacist to start an MRSA screen on the spot with one click. This helped lead to higher screening and earlier discontinuation of MRSA antibiotic therapy.
- **Weight-change alert:** Warns pharmacists when dosing weight changes by more than 25% on a heparin drip or treatment-dose enoxaparin. It came from a staff safety report and flagged 70 patient charts from June to early December.
- **Oritavancin:** Created a dynamic PowerPlan (order set) that flexed based on the patient's location and admit status. Also created a 13-day administration marker on the MAR, and an alert if vancomycin is ordered in that window to prevent duplicate therapy.
- **Pediatric second check:** A build that automated a previously manual process by sending second-check requests automatically to the pharmacist verification queue. This automated about 4,600 requests in 30 days, translating to multiple hours of pharmacist time saved every month.
- **Acetaminophen duplicate:** Warns nurses at administration if any acetaminophen or acetaminophen-containing product was already given in the last 3 hours. Since June, 388 of 1,954 alerts (20%) ended with the dose canceled. Also detects active acetaminophen orders and NPO status to suggest using oral medication when possible.
- **Warfarin interactions:** Dynamic alert that warns pharmacists about possible drug interactions with warfarin on profile during warfarin verification, including the direction and possible strength of interaction. Since late June, 8 of 86 alerts (9%) ended with the warfarin order modified.
- **Once order and PRN once order stop times:** A build that helped implement stop dates onto once-frequency orders, which was something that Cerner support told us was not possible to do. This replaced a manual process that required pharmacists to discontinue orders in a report every morning. In 30 days, it set stop times on 3,085 PRN once orders and 60 pre-op antibiotic orders (46 cefazolin, 8 vancomycin and 6 clindamycin), or about 100 orders a day.
- **Protocol order auto-complete:** Completes pharmacy per-protocol orders once their stop date is reached, so they no longer look active on the MAR. It ran 30 times in 30 days.
- **Bicillin shortage restrictions:** An informational alert that was implemented during Bicillin L-A shortage. This alert would selectively fire for those patients for whom alternatives were available, and did not fire for patients who could not take alternative medications.

**Reports**
- **G-tube route report:** Finds patients with a feeding tube whose medications are still ordered by mouth, and the reverse. Available as a page in PowerChart.
- **Medication history dummy order report:** A Discern Analytics 2.0 report, published to Discern Reporting Portal, that lists patients whose newest medication history includes a dummy order included by technician histories. This helps audit the rate of pharmacist reviews on technican medication histories.

**System build**
- **PowerPlans (order sets):** stroke, transplant, sickle cell, obstetrics, chemotherapy, PCA, and drip protocols.
- **Smart pumps:** Alaris library and guardrails maintenance of concentrations, default rates and limits.
- **Drug database:** Multum updates, dose range checking updates, drug-condition interaction customization (especially for Leapfrog certification), and interaction severity changes.
- **Catalog and formulary maintenance:** therapeutic interchanges, product selection, barcode scanning medication administration, drug price build/HCPCS code assignment, and order sentence cleanup.

## Screenshots

![MRSA screening popup: one click orders the screen during verification.](../images/mrsa-screen-popup.png)
*MRSA screening popup during order verification.*

![Weight-change alert for a patient on enoxaparin (test patient).](../images/weight-change-alert.png)
*Weight-change alert for a patient on enoxaparin.*

![Oritavancin 13-day marker order, written automatically after the dose is given.](../images/oritavancin-mar-marker.png)
*Oritavancin 13-day marker order, written automatically after the dose is given. It also shows up as an entry on the MAR.*

![Alert when vancomycin is ordered within 13 days of oritavancin.](../images/oritavancin-vanc-alert.png)
*Alert when vancomycin is ordered within 13 days of oritavancin.*

![Acetaminophen duplicate alert at administration (test patient).](../images/acetaminophen-alert.png)
*Acetaminophen duplicate alert at administration. The alert also detects NPO status and sugests using PO medicationn when possible.*

![Warfarin alert listing the interacting drugs on profile and the direction of each effect on INR.](../images/warfarin-interaction-alert.png)
*Warfarin alert listing the interacting drugs on profile and the direction of each effect on INR.*

![Bicillin L-A shortage alert with restriction criteria and alternative treatments.](../images/bicillin-shortage-alert.png)
*Bicillin L-A shortage alert with restriction criteria and alternative treatments.*

![G-tube route report (test patients).](../images/gtube-report.png)
*G-tube route report (test patients).*

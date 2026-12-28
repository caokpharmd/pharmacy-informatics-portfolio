# Pharmacy Informatics portfolio

My name is Kevin Cao, and I am an informatics pharmacist working in an inpatient setting. Welcome to my online build portfolio. This repo is my showcase and demonstration of various decision support, automation, and custom applications and pages I built for Cerner/Oracle Health's electronic medical record.

**[Try the vancomycin calculator](https://caokpharmd.github.io/pharmacy-informatics-portfolio/vancomycin-calculator/demo.html)** (Original build runs within the EMR/Cerner, but this test version runs in the browser)

| Project | Problem | What I built | Result |
|---|---|---|---|
| [Vancomycin AUC calculator](vancomycin-calculator/) | Pharmacists previously used an Excel workbook for vancomycin dosing | An application page inside Cerner's PowerChart that fills itself in from the medication administration record, chart data, and patient demographics  | Significantly increased the efficiency of vancomycin dosing. Removed possibility for typographical error by removing manual data entry.|
| [PRN duplicate therapy](prn-duplicates/) | Multiple duplicate PRN orders for the same indication, which could be a Joint Commission finding.| Five rules that automate hospital protocol to reduce duplicate orders and alert a pharmacist if the duplicate was not automatically resolved. | About 1,460 duplicates resolved automatically in 30 days, with no alert. |
| [Extended-infusion antibiotics](extended-infusion/) | Patients would receive the first dose of an extended infusion antibiotic over multiple hours, delaying time to reach therapeutic concentrations  | An automated rule that adds the 30-minute first dose and retimes the extended infusion | 160 orders converted to a 30-minute first dose plus extended infusion in the first 17 days, leading to patients receiving therapeutic levels of antibiotics without delay. |
| [Medication history MPage and alert](medication-history/) | Medication histories performed by pharmacy often found discrepancies between what the patient took at home and what was ordered inpatient. The medication review process and communication with physicians were major strains and barriers to accurate medication reconciliation. | A color-coded comparison app built into the EMR to catch medication reconciliation discrepancies, plus a color-coded alert in the EMR showing what changed since a physician last reviewed it | Significant uplift in speed and accuracy of medication history reviews. Alert replaced phone calls to providers about medication histories. In its first days live, 29 users recorded 162 reviews across 147 visits. |
| [Potassium duplicate alert](potassium-alert/) | Patients would receive repeat and duplicate potassium orders, sometimes from different providers. | A smart alert that checks timing of labs, doses given and the ordering personnel before it interrupts anyone | Alerted on 6% of checks in about the first week; providers canceled the order on 20 of the first 65 alerts (31%). |

[More builds](more-builds/) Link to other builds including safety alerts, order sets, Alaris smart pumps and reports.

## Impact numbers

- **About 4,600** pediatric second-check requests sent automatically in 30 days
- **About 1,460** PRN duplicates handled without an alert in 30 days
- **3,145** once orders given an automatic stop time in 30 days, or about 100 a day: 3,085 PRN once orders and 60 pre-op antibiotic orders
- **160** antibiotic orders converted to a 30-minute first dose plus extended infusion, in the first 17 days
- **162** medication history reviews recorded by 29 users across 147 visits, December 15 to 18
- **31%** of potassium alerts (20 of 65) ended with the provider canceling the order, December 1 to 18
- **20%** of acetaminophen duplicate alerts (388 of 1,954) ended with the dose canceled, since June

## About this repo

- Screenshots show test patients. No PHI or other live patient information exists in this repo.
- Impact data comes from production domain queries and reports.
- Rules and builds were built without assistance in the spring and summer of 2026.
- Programming has been increasingly assisted by Claude Code and Cursor agents starting at the end of summer 2026.

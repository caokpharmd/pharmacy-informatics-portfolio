# PRN duplicate therapy

Live since June 2026

## Background
Patients often had several as-needed orders for the same indication, with nothing telling the nurse which to give first. A reduction in duplicate orders became a department-wide process improvement plan (PIP), where pharmacists had to sort duplicates out by hand to help meet Joint Commission standards. I was tasked to help build automated rules/logic to help meet our PIP goals.

## My approach and build
An alert for every duplicate would have added to alert fatigue. Instead, the rules automatically fix duplicates if covered by policy. If the duplicate could not be automatically resolved per policy, then an alert fires for the pharmacist.

| # | When the orders share… | The rule… |
|---|---|---|
| 1 | Drug, route and PRN reason | Automatically discontinues the older order, with a comment citing policy, and sends it to the pharmacist's queue |
| 2 | Drug and reason, different route | Adds "use PO first", or "use IV/PR if PO not tolerated or ineffective" |
| 3 | PRN reason of constipation, oral and rectal routes | Adds "use PO before PR" |
| 4 | The same pain scale | Ranks them: non-opioid before opioid, oral before IV |
| 5 | A PRN reason the first four didn't resolve | Alerts the pharmacist at order verification |

## Rollout
I released the rules one at a time from late June to late July 2026, starting with the simplest (exact duplicates). The pharmacists, the physician educator, and nurse educators were informed with the exact workflow changes and rule logic after every release. The incremental releases allowed me to address user feedback and fix any issues if they arose.

## Safety and design decisions
- **Any manual instructions take priority:** If a provider had specific instructions on usage, then the automated rules would not make any changes.
- **Exclusions:** PACU orders and the PRN reason "other (see comment)". Rule 1 also skips new one-time orders.
- **Automated actions are visible to the users:** Automated comments and discontinued orders are always still seen by a pharmacist during the verification process.

## Results
Over 30 days in November–December 2026:

| Rule | Times it acted |
|---|---|
| 1. Older duplicate discontinued | 134 |
| 2. Route instruction added | 163 |
| 3. Bowel care instruction added | 704 |
| 4. Pain ranking added | 457 |
| **Handled without an alert** | **1,458** |
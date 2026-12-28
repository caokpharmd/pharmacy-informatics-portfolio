# Vancomycin AUC calculator

**[Open the demo](https://caokpharmd.github.io/pharmacy-informatics-portfolio/vancomycin-calculator/demo.html)** · Live since October 2026

## Background
Since 2022, pharmacists had dosed vancomycin with an Excel workbook. Every weight, creatinine, level and dose time had to be found in the chart and typed in manually. Calculated data from the workbook then had to be entered back into the chart for documentation by hand. I was responsible for creating a better way for our staff to interface with the calculator.

## What I built
A page inside PowerChart that pulls in that data and returns the same numbers as the workbook.

- **Initial dose:** loading dose range, maintenance dose, and predicted AUC24, peak and trough.
- **Revision:** patient-specific kinetics from two levels. The program automatically picks the likely peak, trough, and matching doses. The pharmacist can change any of them.
- **Guardrails:** a predicted AUC24 outside 400–600 shows as an error. Oral vancomycin is excluded from administrations.

- **Update (December 2026):** finds a loading dose that was ordered or given and includes it in the initial-dose curve. A button saves a draft pharmacy note, based on the department's existing vancomycin note template, and opens it in PowerChart for the pharmacist to finish.

![Initial dose tab, filled in from the chart](../images/vanc-initial-dose.png)
![Recommended dose and predicted levels](../images/vanc-recommended-dose.png)
![Revision tab with two measured levels](../images/vanc-revision.png)
![Current and new regimen curves](../images/vanc-revision-curve.png)

## How I rolled it out
- **Same math first.** The first version kept the workbook's inputs, outputs and equations, so pharmacists could trust it from day one. New features waited until staff were used to it.
- **Tested before release.** I back-tested it against the workbook with data from real patients and found no discrepancies.
- **Staged access.** At first only my own login could open it in the test domain. Then pharmacy leadership and the infectious diseases pharmacist tested it. In October 2026 I released it to pharmacists, managers and students.

## How it works
| Part | Job |
|---|---|
| [`ccl/pha_vanc_calc_mp.prg`](ccl/pha_vanc_calc_mp.prg) | Reads the chart and passes it to the page as JSON |
| [`pha_vanc_chart.js`](static_content/js/pha_vanc_chart.js) | Cleans the chart data and pairs levels with doses |
| [`pha_vanc_pk.js`](static_content/js/pha_vanc_pk.js) | All the pharmacokinetic equations |
| [`pha_vanc_ui.js`](static_content/js/pha_vanc_ui.js) | User interface elements and pharmacokinetic visualization charts |

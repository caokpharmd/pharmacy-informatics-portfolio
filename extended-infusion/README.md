# Extended-infusion antibiotics

Live since December 2026

## Background
Cefepime, piperacillin-tazobactam and meropenem default to a 3- or 4-hour infusion. Sepsis guidelines and the literature support giving the first dose over 30 minutes, so the drug reaches effective levels quickly, then switching to extended infusions. Doing that correctly takes two orders with the right start times, which providers rarely entered, and pharmacists would commonly miss. I was asked by the assistant director of clinical services to come up with an electronic solution to this issue.

## What I built
When a qualifying antibiotic order is placed by a provider in PowerChart, the rule creates two orders. The first order infuses over 30 minutes and is set to start now, while the second order has the extended infusion duration with its start time pushed back by the interval in hours. It will also change the frequency to its equivalent "INT" frequency. For example, a TID order will be pushed back 8 hours after the initial 30-minute infusion and its frequency will be changed to every 8 hr INT.

![One cefepime order turned into a 30-minute first dose and a 4-hour extended infusion](../images/extinf-two-orders.png)

## Design Considerations
The rule does not fire for these specific situations:
- The same antibiotic was given in the last 24 hours.
- A first dose was already ordered in the last 4 hours.
- The provider changed the infusion time on purpose away from the defaults.
- The order is PRN, or was already converted.

## Early results
In the first 17 days (December 2 to 18), it converted 160 orders to infuse the first dose over 30 minutes: 82 cefepime, 43 meropenem and 35 piperacillin-tazobactam.

## Code
[`pha_extinfusion.prg`](pha_extinfusion.prg) (CCL, built with AI help)

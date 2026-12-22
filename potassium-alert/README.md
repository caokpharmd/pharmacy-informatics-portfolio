# Potassium duplicate alert

Live since December 2026

## Background
While reviewing near misses that pharmacists had caught, pharmacy leadership found an oral potassium replacement entered an hour after another one, with no warning to the provider. Different providers can order potassium for the same low result without seeing each other's orders. Repeat doses are often intended, so a simple duplicate alert would be insufficient and contribute to alert fatigue. In fact, auditing all existing duplicate therapy alerts found that potassium duplicate alerts were overridden over 95% of the time. I was tasked to create a smarter alert to help catch and warn providers without contributing to alert fatigue.

## When it fires
A provider signs a scheduled potassium order due within the hour, **and** either:
- potassium is already on the profile, ordered by someone else or by the same provider more than 4 hours ago, or
- a dose was given in the last 4 hours.

## When it stays quiet
- A new potassium level was drawn after the last dose, so the provider is acting on fresh data.
- Potassium was under 3.0 and less than 80 mEq has been given since. Phosphate doses are converted from mmol to mEq.
- The order is PRN, or starts more than an hour from now. Maintenance IV fluids with potassium don't count.

The message shows the latest level, the active orders and recent doses.

![Alert text](../images/potassium-alert.png)

## Early results
In about the first week, 20 of 320 checks (6%) led to an alert. From December 1 to 18, providers canceled the new order on 20 of 65 alerts (31%). These numbers are small, so I'd recheck after a few months.
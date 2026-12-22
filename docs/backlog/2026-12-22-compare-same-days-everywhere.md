---
status: idea
type: bug
created: 2026-12-22
updated: 2026-12-22
---
# Compare a running period with the same days in the category deep dive and wealth growth

The summary cards, `mom_spending` and `income_growth` compare a running period with the same days
of the previous one (`InsightGranularity.previousPeriodToDate`). The category deep dive's "was /
now" card (`InsightsService.categoryDeepDivePeriods`) and `wealth_growth` still take the whole
previous period, so in the first half of a month they show a saving that is not one yet.

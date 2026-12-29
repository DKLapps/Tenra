---
status: idea
type: bug
created: 2026-12-22
updated: 2026-12-30
---
# Compare a running period with the same days in the category deep dive

The summary cards and Analytics' cards compare a running period with the same days of the previous
one (`InsightGranularity.previousPeriodToDate`). The category deep dive's "was / now" card
(`InsightsService.categoryDeepDivePeriods`) still takes the whole previous period, so in the first
half of a month it shows a saving that is not one yet.

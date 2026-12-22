---
status: active
decided: 2026-10-06
by: owner
---
# No automatic repairs that move balances

**No automatic repairs that move balances** (2026-10-06): a transfer out of a deposit lowers
its interest base by the raw amount (pinned by a characterization test); changing an
account's currency doesn't reconvert its transactions; transfers saved without a target
amount before the edit fix stay as saved.

2026-12-22, for recurring income saved as an expense before 1.13: the person sees a list and
fixes it with one button (`IncomeRepairView`, [domains/recurring.md](../domains/recurring.md)); nothing changes
before that.

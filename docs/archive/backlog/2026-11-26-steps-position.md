---
status: done
type: chore
priority: 2
size: s
created: 2026-11-26
updated: 2026-12-23
pr: 268
branch: claude/project-thread-ndfq11
---
# steps.position

**`steps.position`** (VoiceOver "Step 2 of 4" of DesignKit's `StepTracker` in the CSV import) is
not in Tenra's tables: the key takes its numbers from `defaultValue`'s interpolation, so check
on a device that a table value with `%lld` gets them before adding it.

Done: the key is in the 12 tables, and `DesignKitStringsTests` checks that a table's value gets the
numbers, in the language's order.

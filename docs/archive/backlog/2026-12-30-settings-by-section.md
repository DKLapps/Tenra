---
status: done
type: feature
priority: 2
size: l
created: 2026-12-30
updated: 2026-12-30
pr: PRNUM
---
# Settings by section, and a complete "Delete all data"

Why: the settings had become one list of 33 rows, and "Full data reset" kept the captured payments, the
merchants, the cards and the learned accounts while it said that everything was gone.

Done when:
- all 33 settings are in their section and work; the ways to them from Ten, the notifications and the UI
  tests lead there;
- after "Delete all data" nothing about the person's money is left but what the question names
  (`RememberedDataEraserTests`);
- the screens are looked at in both themes, on a small iPhone and in long languages;
- all 12 languages have the strings.

Notes: the decision, [2026-12-30-settings-by-section](../../decisions/2026-12-30-settings-by-section.md). The site's
words for the release day are in [release-notes.md](../../release-notes.md), "On the release day".

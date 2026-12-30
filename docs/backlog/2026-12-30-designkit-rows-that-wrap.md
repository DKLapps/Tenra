---
status: ready
type: bug
priority: 3
size: s
created: 2026-12-30
updated: 2026-12-30
---
# DesignKit's rows when the title takes two lines or the text is very large

Why: found on the settings by section (`UniversalRow`, seen on the renders of 2026-12-30 in ru, kk, de and it).

Done when:
- the four points below are in DesignKit and Tenra is on that version;
- the title of a button row (`accessory: .action`) that wraps stays leading: the button centres it now, so Settings
  draws its one such row itself (`SettingsDestructiveRow`), which then goes;
- at the accessibility text sizes the divider starts at the title: its inset stays 24 pt wide while the icon grows;
- a long word of a title ("Конфиденциальность", "Хабарландырулар") is not cut in the middle without a hyphen at those
  sizes;
- a row's value that does not fit beside the title goes under it, as at the accessibility sizes, instead of being cut.

Notes: the values in Tenra's settings are one short word because of the last point
([design-system.md](../design-system.md) §4, Settings).

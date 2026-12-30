---
status: ready
type: bug
priority: 3
size: s
created: 2026-12-30
updated: 2026-12-30
---
# The guides' pages are cut in a straight line at the bars

Why: the Wallet automation and bank notification guides (`WalletSetupGuideView`,
`BankNotificationGuideView`) page like the category screens did, inside the safe area, so a page that
scrolls ends in a straight cut under the navigation bar and over the button.

Done when:
- a guide's page goes under the navigation bar and the button with the soft edge;
- its top starts under the navigation bar on every page, after a swipe, on a small and a large iPhone, in
  Settings and in the sheet.

Notes: the category screens' fix (`.ignoresSafeArea(.container, edges: .vertical)` on the pager, PR 298) does
not fit here: with the `safeAreaBar` under the pager iOS moves the pages up by half of the bottom inset, and
the picture stays under the navigation bar (seen on a simulator with iOS 26; Apple forums, thread 856309).

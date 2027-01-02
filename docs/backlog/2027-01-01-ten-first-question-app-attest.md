---
status: in-progress
type: bug
priority: 2
size: s
created: 2027-01-01
updated: 2027-01-01
branch: claude/tenra-1-13-release-sc0fpv
---
# Ten's first question waits a minute and fails when Apple's App Attest does not answer

Why: on 2026-12-31 build 124 was opened outside TestFlight on a fresh iPhone 16 Pro (most likely App Review). The
first question waited 62 seconds and ended in "Something went wrong. Try again." (`com.apple.devicecheck.error` 0,
`unknownSystemFailure`). It happens before Ten's server is asked for the answer, while the phone registers its key
with Apple. "Try again" registers from the start, but it was not pressed.

Done when:
- A registration waits for Apple 20 seconds at most and tries once more by itself (`AgentAttestation`, tests in
  `AgentAttestationTests`).
- It is merged after 1.13 is approved, or goes into the fix build if App Review sends 1.13 back.

Notes: the only such error in PostHog in 30 days. Apple's words on `attestKey`: `serverUnavailable` is tried again with
the same key and hash.

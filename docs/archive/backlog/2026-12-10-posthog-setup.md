---
status: done
type: growth
priority: 2
size: s
created: 2026-12-10
updated: 2026-12-10
pr: 180
---
# PostHog insights

Зачем: события уже идут в PostHog ([domains/analytics.md](../../domains/analytics.md) §PostHog),
но без инсайтов воронок, retention и churn не видно.

Готово, когда:
- В PostHog созданы инсайты из §PostHog: воронки онбординга, paywall и триала, retention,
  churn, `app_error` по `area`, и дашборд «Tenra: воронки и удержание».

Заметки: сделано 10.12: ключ проекта и регион US в `Tenra/Info.plist`, интеграция RevenueCat →
PostHog (имена по умолчанию, выручка после комиссии и налогов), «Discard client IP data» в
PostHog, App Privacy в App Store Connect обновлён и опубликован. Инсайты и дашборд
«Tenra: воронки и удержание» созданы 10.12 через коннектор PostHog:
https://us.posthog.com/project/806327/dashboard/2485789

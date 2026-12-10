---
status: ready
type: growth
priority: 1
size: s
created: 2026-12-10
updated: 2026-12-10
---
# Turn PostHog on

Зачем: код PostHog в `main` молчит, пока в Info.plist пустой `PostHogAPIKey`; без ключа нет ни
воронок, ни ошибок, ни churn ([domains/analytics.md](../domains/analytics.md) §PostHog).

Готово, когда:
- [x] В PostHog: Project settings → «Discard client IP data» включено (основатель, 10.12).
- События `rc_*` видны в PostHog (интеграция в RevenueCat подключена 10.12: имена по
  умолчанию, US, выручка после комиссии и налогов).
- [x] В App Store Connect → App Privacy добавлено (основатель, 10.12) (Analytics, не связано с человеком, не для
  слежки): Usage Data › Product Interaction, Diagnostics › Crash Data и Other Diagnostic Data,
  Identifiers › Device ID; до отправки версии с ключом.
- В PostHog созданы инсайты из §PostHog: воронки онбординга, paywall и триала, retention,
  churn, `app_error` по `area`.

Заметки: ключ проекта и регион US уже в `Tenra/Info.plist`, так что следующая сборка шлёт события. Политика конфиденциальности уже описывает PostHog (docs/public/privacy-policy.html).

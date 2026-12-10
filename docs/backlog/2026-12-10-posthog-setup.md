---
status: blocked
type: growth
priority: 1
size: s
created: 2026-12-10
updated: 2026-12-10
needs-owner: "RevenueCat → PostHog integration; Discard client IP data in PostHog; App Privacy label in App Store Connect"
---
# Turn PostHog on

Зачем: код PostHog в `main` молчит, пока в Info.plist пустой `PostHogAPIKey`; без ключа нет ни
воронок, ни ошибок, ни churn ([domains/analytics.md](../domains/analytics.md) §PostHog).

Готово, когда:
- В PostHog: Project settings → «Discard client IP data» включено.
- В RevenueCat: Integrations → PostHog подключено (ключ проекта PostHog, регион), события
  `rc_*` видны в PostHog.
- В App Store Connect → App Privacy добавлено (Analytics, не связано с человеком, не для
  слежки): Usage Data › Product Interaction, Diagnostics › Crash Data и Other Diagnostic Data,
  Identifiers › Device ID; до отправки версии с ключом.
- В PostHog созданы инсайты из §PostHog: воронки онбординга, paywall и триала, retention,
  churn, `app_error` по `area`.

Заметки: ключ проекта и регион US уже в `Tenra/Info.plist`, так что следующая сборка шлёт события. Политика конфиденциальности уже описывает PostHog (docs/public/privacy-policy.html).

---
status: done
type: growth
priority: 2
size: s
created: 2026-12-11
updated: 2026-12-11
pr: 197
---
# Первая трата в PostHog

Зачем: событие `entry` в PostHog не отличает трату от дохода или перевода, поэтому воронку
«Установка → первая трата» не построить.

Готово, когда:
- `entry` в PostHog несёт `entry_type` (`expense`, `income`, `other`), сервер Tenra видит
  `entry` как раньше.
- В дашборде «Tenra: воронки и удержание» есть воронка «Установка → первая трата».

Заметки: события пейвола (`paywall` с `paywall_step` shown, purchase_started, purchased) и
первая запись (`entries` 1) уже шли с 1.11, их новые события не нужны
([domains/analytics.md](../../domains/analytics.md) §PostHog).

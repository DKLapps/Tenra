---
status: done
type: chore
priority: 1
size: m
created: 2026-12-21
updated: 2026-12-21
branch: claude/project-thread-rm1hxh
pr: 244
---
# События первого дня: откуда открыли, форма ввода, способ записи, подсказки

Зачем: разбор воронок 1.11-1.12 (https://claude.ai/artifact/V8ZuzeyB4rCKcGy7YZsynn) упёрся в
слепые места: `open` не знает, пришёл человек с напоминания или с иконки; `entry` не знает,
записали трату формой, Тэном, голосом или Siri; не видно, открывали ли форму ввода и бросили ли
её; не видно, показалась ли подсказка на сетке категорий и сняли ли её.

Готово, когда:
- `open_via` считает тап по уведомлению (по типу) и по ссылке `tenra://`, файлу;
- `entry_form` считает opened, typed, saved, invalid, closed с `entry_source` в PostHog;
- `entry` несёт `entry_method` (form, ten, voice, intent, wallet, other) в PostHog;
- `hint` считает показ и снятие трёх подсказок;
- серверный список `server/assistant/src/events.ts` принимает новые значения, тесты сервера и
  приложения зелёные; docs/domains/analytics.md описывает события.

Заметки: Worker надо выкатить (assistant.yml, deploy) до выхода 1.13, иначе сервер отвергнет
пакет с новыми значениями. Судить 1.13 по инсайту TYvYTl6d на дашборде 2485789.

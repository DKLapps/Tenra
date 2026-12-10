---
status: in-progress
type: feature
priority: 2
size: m
created: 2026-12-10
updated: 2026-12-10
branch: claude/phosphor-icons
pr: 183
---
# Иконки Phosphor в Tenra

Зачем: владелец выбрал Phosphor для всех приложений (2026-12-09) и проверил его в Gallery
(2026-12-10). Задачи 7–9 плана DesignKit `docs/plans/2026-12-09-phosphor-rollout.md`.

Готово, когда:
- `migrate.py --rules symbols` прогнан по Tenra и TenraWidgets, `designkit_lint.py tokens`
  не находит `system-symbol`;
- `DesignKitPhosphor` подключён к Tenra и TenraWidgetsExtension, `DesignKitTheme.symbols =
  .phosphor` стоит в `DesignKitBridge.configure()` и в `TenraWidgetsBundle.init()`;
- CI зелёный, PR смержен, сборка в TestFlight;
- владелец посмотрел иконки, выбор иконки категории и виджеты на телефоне.

Заметки: App Shortcuts (`systemImageName:`) и кнопка Пункта управления остаются на символах
Apple: их рисует чужой процесс. Пин DesignKit уже 8.32.0 (workflow обновления снова работает
после переезда в DKLapps).

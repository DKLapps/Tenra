---
status: ready
type: chore
priority: 3
size: s
created: 2026-12-11
updated: 2026-12-11
---
# Круг с подписью в центре панели в DesignKit

Зачем: круг Тэна со статусной капсулой в чате собран в Tenra прямо на `.glassEffect`
(`AssistantChatView.mascotBadge`); по правилу DesignKit (DES-1) компонент живёт там, с общим
именем и API (аватар в центре панели с подписью), а в Tenra остаётся только Тэн внутри.

Готово, когда:
- в DesignKit есть компонент: слот для аватара, подпись, размеры круга и подъём в панель;
- `AssistantChatView` использует его, вид на устройстве тот же.

Заметки: размеры сейчас в `AssistantMetrics.chatBadge*`; план
[plans/2026-12-10-ten-full-agent.md](../plans/2026-12-10-ten-full-agent.md) §3.

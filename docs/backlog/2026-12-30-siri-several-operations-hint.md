---
status: blocked
type: chore
priority: 3
size: s
created: 2026-12-30
updated: 2026-12-30
needs-owner: "решить: Siri сохраняет все операции фразы, как вкладка «Голос», или подсказка перестаёт говорить про Pro"
---
# Siri says several operations at once need Tenra Pro, the app no longer asks for it

Why: `intent.log.savedWithProHint` ("Logging several at once is part of Tenra Pro", 12 languages) is said when
a phrase to Siri held several operations. Since 1.13 the Voice tab saves them all without Pro as one of the
month's 10 voice records, so the sentence is true for Siri alone and sells what the app gives for free.

Done when:
- a phrase with several operations is either saved whole through Siri, or the sentence sends to the app
  without naming Pro, in all 12 languages;
- [domains/intents.md](../domains/intents.md) §2.3 says the same.

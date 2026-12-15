# Tenra 1.12: What's New and the checklist

1.11 is in the store (build 101, sent to App Review on 2026-12-12; its notes:
[archive/release-notes-1.11.md](archive/release-notes-1.11.md)). **The next version is 1.12**, so
that Ten's new reply cards reach people while the US ads test runs
([decisions/2026-12-14-ads-us-test.md](decisions/2026-12-14-ads-us-test.md)).

Builds of 1.12 so far: 103 (`8537117`, no crash symbols), 104 (`c7758af`, no crash symbols),
**105** (`5ed50c3`, internal TestFlight since 2026-12-15 03:18 UTC, symbols in PostHog). `main`
has moved on since 105 with PR 216 (Ten's outcome counters, deposit transfers and subcategories in
Ten's records) and PR 217 (Ten's trial offer on Home), so the build to send is **106 from `main`**
unless the founder picks 105. The lines and checks marked *(106)* below go only with that build.

What's New goes in 14 blocks (en-US, ru, en-GB with ru's text, de-DE, es-ES, es-MX, fr-FR, fr-CA,
tr, pt-BR, it, uk, ja, ko), as for 1.11. `prepare-version` (Actions → App Store Connect,
[asc.md](asc.md)) pastes them into App Store Connect. No em dashes (user rule). With build 105,
drop the second bullet of every block.

## en-US

```
What's new in Tenra:
• New cards in Ten's replies: where your money went on one bar, two periods side by side with the categories that changed most, an amount with its trend line, the payments ahead by date, your savings goals, and a calendar of the days you spent the most. Ask "Where did my money go in October?" or "What payments are coming up?"
• Ten records more for you: transfers to and from a deposit, and an expense straight into its subcategory.
• The free trial offer at the end of getting started now shows once.
```

## ru

```
Что нового в Tenra:
• Новые карточки в ответах Тэна: на что ушли деньги одной полосой, два периода рядом с категориями, которые изменились сильнее всего, сумма с линией тренда, платежи впереди по датам, ваши цели и календарь дней, когда вы тратили больше всего. Спросите «На что ушли деньги в октябре?» или «Какие платежи впереди?»
• Тэн записывает больше: переводы на депозит и с депозита, а трату сразу в её подкатегорию.
• Предложение бесплатного пробного периода в конце знакомства с приложением теперь показывается один раз.
```

## en-GB

```
Что нового в Tenra:
• Новые карточки в ответах Тэна: на что ушли деньги одной полосой, два периода рядом с категориями, которые изменились сильнее всего, сумма с линией тренда, платежи впереди по датам, ваши цели и календарь дней, когда вы тратили больше всего. Спросите «На что ушли деньги в октябре?» или «Какие платежи впереди?»
• Тэн записывает больше: переводы на депозит и с депозита, а трату сразу в её подкатегорию.
• Предложение бесплатного пробного периода в конце знакомства с приложением теперь показывается один раз.
```

## de-DE

```
Neu in Tenra:
• Neue Karten in Tens Antworten: wohin Ihr Geld ging auf einem Balken, zwei Zeiträume nebeneinander mit den Kategorien, die sich am stärksten verändert haben, ein Betrag mit seiner Trendlinie, die anstehenden Zahlungen nach Datum, Ihre Sparziele und ein Kalender der Tage, an denen Sie am meisten ausgegeben haben. Fragen Sie „Wohin ist mein Geld im Oktober gegangen?“ oder „Welche Zahlungen stehen an?“
• Ten trägt mehr für Sie ein: Überweisungen auf ein Sparkonto und von einem Sparkonto, und eine Ausgabe gleich in ihre Unterkategorie.
• Das Angebot für den kostenlosen Testzeitraum am Ende des Kennenlernens erscheint jetzt nur einmal.
```

## es-ES

```
Novedades en Tenra:
• Tarjetas nuevas en las respuestas de Ten: en qué se fue tu dinero en una sola barra, dos periodos uno al lado del otro con las categorías que más cambiaron, un importe con su línea de tendencia, los próximos pagos por fecha, tus metas y un calendario de los días en que más gastaste. Pregunta «¿En qué se fue mi dinero en octubre?» o «¿Qué pagos tengo por delante?»
• Ten registra más por ti: transferencias a un depósito y desde un depósito, y un gasto directamente en su subcategoría.
• La oferta de prueba gratuita al final de la presentación de la app ahora aparece una sola vez.
```

## es-MX

```
Novedades en Tenra:
• Tarjetas nuevas en las respuestas de Ten: en qué se fue tu dinero en una sola barra, dos periodos uno al lado del otro con las categorías que más cambiaron, un monto con su línea de tendencia, los próximos pagos por fecha, tus metas y un calendario de los días en que más gastaste. Pregunta «¿En qué se fue mi dinero en octubre?» o «¿Qué pagos tengo por delante?»
• Ten registra más por ti: transferencias a un depósito y desde un depósito, y un gasto directamente en su subcategoría.
• La oferta de prueba gratuita al final de la presentación de la app ahora aparece una sola vez.
```

## fr-FR

```
Nouveautés de Tenra :
• De nouvelles cartes dans les réponses de Ten : où est passé votre argent sur une seule barre, deux périodes côte à côte avec les catégories qui ont le plus changé, un montant avec sa courbe de tendance, les paiements à venir par date, vos objectifs et un calendrier des jours où vous avez le plus dépensé. Demandez « Où est passé mon argent en octobre ? » ou « Quels paiements arrivent ? »
• Ten enregistre davantage pour vous : les virements vers un compte épargne et depuis un compte épargne, et une dépense directement dans sa sous-catégorie.
• L’offre d’essai gratuit à la fin de la découverte de l’app ne s’affiche plus qu’une fois.
```

## fr-CA

```
Nouveautés de Tenra :
• De nouvelles cartes dans les réponses de Ten : où est passé votre argent sur une seule barre, deux périodes côte à côte avec les catégories qui ont le plus changé, un montant avec sa courbe de tendance, les paiements à venir par date, vos objectifs et un calendrier des jours où vous avez le plus dépensé. Demandez « Où est passé mon argent en octobre? » ou « Quels paiements s’en viennent? »
• Ten enregistre plus de choses pour vous : les virements vers un compte épargne et depuis un compte épargne, et une dépense directement dans sa sous-catégorie.
• L’offre d’essai gratuit à la fin de la découverte de l’app ne s’affiche maintenant qu’une fois.
```

## tr

```
Tenra'daki yenilikler:
• Ten'in cevaplarında yeni kartlar: paranın nereye gittiği tek bir çubukta, en çok değişen kategorilerle iki dönem yan yana, trend çizgisiyle bir tutar, tarihe göre yaklaşan ödemeler, hedeflerin ve en çok harcadığın günlerin takvimi. "Ekimde param nereye gitti?" ya da "Hangi ödemeler yaklaşıyor?" diye sor.
• Ten senin için daha fazlasını kaydeder: mevduata ve mevduattan transferler, bir harcamayı da doğrudan alt kategorisine.
• Uygulamayla tanışmanın sonundaki ücretsiz deneme teklifi artık yalnızca bir kez gösterilir.
```

## pt-BR

```
Novidades no Tenra:
• Novos cartões nas respostas do Ten: para onde foi o seu dinheiro em uma só barra, dois períodos lado a lado com as categorias que mais mudaram, um valor com a sua linha de tendência, os próximos pagamentos por data, suas metas e um calendário dos dias em que você mais gastou. Pergunte "Para onde foi meu dinheiro em outubro?" ou "Quais pagamentos vêm por aí?"
• O Ten registra mais para você: transferências para um depósito e de um depósito, e um gasto direto na sua subcategoria.
• A oferta de teste grátis no fim da apresentação do app agora aparece uma vez só.
```

## it

```
Novità in Tenra:
• Nuove schede nelle risposte di Ten: dove sono finiti i tuoi soldi in un’unica barra, due periodi affiancati con le categorie che sono cambiate di più, un importo con la sua linea di tendenza, i prossimi pagamenti per data, i tuoi obiettivi e un calendario dei giorni in cui hai speso di più. Chiedi «Dove sono finiti i miei soldi a ottobre?» o «Quali pagamenti mi aspettano?»
• Ten registra di più per te: i trasferimenti verso un deposito e da un deposito, e una spesa direttamente nella sua sottocategoria.
• L’offerta di prova gratuita alla fine della presentazione dell’app ora compare una sola volta.
```

## uk

```
Що нового в Tenra:
• Нові картки у відповідях Тена: на що пішли гроші однією смугою, два періоди поруч із категоріями, які змінилися найбільше, сума з лінією тренду, платежі попереду за датами, ваші цілі й календар днів, коли ви витрачали найбільше. Запитайте «На що пішли гроші в жовтні?» або «Які платежі попереду?»
• Тен записує більше: перекази на депозит і з депозиту, а витрату одразу в її підкатегорію.
• Пропозиція безкоштовного пробного періоду наприкінці знайомства із застосунком тепер показується один раз.
```

## ja

```
Tenraの新機能:
• テンの回答に新しいカード：お金の使い道を1本のバーで、2つの期間を並べて大きく変わったカテゴリと一緒に、金額とその推移の線、日付順の今後の支払い、貯金目標、そしていちばん使った日がわかるカレンダー。「10月のお金は何に使った？」や「これからの支払いは？」と聞いてみてください。
• テンが記録できることが増えました：預金への振替と預金からの振替、そして支出をそのままサブカテゴリへ。
• アプリの紹介の最後に出る無料トライアルの案内が、1回だけ表示されるようになりました。
```

## ko

```
Tenra의 새로운 기능:
• 텐의 답변에 새 카드: 돈이 어디에 쓰였는지 막대 하나로, 가장 많이 바뀐 카테고리와 함께 두 기간을 나란히, 추세선이 있는 금액, 날짜별 다가오는 결제, 저축 목표, 그리고 가장 많이 쓴 날을 보여 주는 달력. "10월에 돈을 어디에 썼어?"나 "앞으로 어떤 결제가 있어?"라고 물어보세요.
• 텐이 더 많이 기록해 줘요: 예금으로 보내는 이체와 예금에서 받는 이체, 그리고 지출을 바로 하위 카테고리에.
• 앱 소개 마지막에 나오는 무료 체험 안내가 이제 한 번만 표시돼요.
```

## In this version (since build 101)

- **Ten's reply cards, stage 2** (PR 204, [plans/2026-12-11-ten-reply-ui.md](archive/plans/2026-12-11-ten-reply-ui.md)):
  `breakdown` (a bar of shares, top 5 and "other"), `compare` (two periods and the groups that
  moved), `callout` (a note on its own banner), a sparkline under a metric.
- **Ten's reply cards, stage 3** (PR 211): `timeline` (payments ahead), `goals` (goal cards, a tap
  opens the goal), `heatmap` (a calendar of days). The server's prompt uses a block only when the
  app names it on its `blocks:` line, so older versions are not touched. Prompt 2026-12-14.2 is
  deployed.
- **The onboarding trial offer shows once** (PR 206): onboarding ends after the paywall sheet is
  gone, so the sheet no longer comes back for a moment.
- **RevenueCat's app user id is aliased onto the PostHog person** (PR 212), so purchases made
  before PostHog joined the same person.
- **Crash symbols** reach PostHog again (PR 218, hog pinned at 1.2.1).
- DesignKit 9.2.1.
- *(106)* **Ten's records** (PR 216): a transfer to and from a deposit, an expense into a
  subcategory, and a guessed source account marked on the card; new counters `ten_turn`,
  `ten_draft` status and `ten_not_that`. The server takes them (deployed 2026-12-15).
- *(106)* **Ten's trial offer on Home** (PR 217, [plan-sales.md](plan-sales.md) §5 D5): the card
  «Попробуйте Tenra Pro бесплатно» under the history card once the app is in use (10 records, or a
  week since install with 3), for free people who never had Pro, once, never within a day of the
  onboarding offer. Paywall source `trial_offer`; the server takes it (deployed 2026-12-15).

## Phone checks

- **Ten's cards, stage 2**: «На что ушли деньги в октябре?» (a bar of shares with "Other»),
  «Почему в ноябре я потратил больше, чем в октябре?» (two periods, then the categories that moved,
  red for a rise in spending), «Как менялись мои траты по месяцам?» (an amount with a trend line).
- **Ten's cards, stage 3**: «Какие платежи впереди до зарплаты?» (payments with dates and amounts),
  «Как дела с моими целями?» (goal cards, a tap opens the goal), «В какие дни октября я тратил
  больше всего?» (a calendar of days tinted red, a tap on a day shows its sum).
- Both in light and dark mode and at a large text size; English as well as Russian.
- **Onboarding trial offer once** (Settings › Diagnostics › reset onboarding, or a fresh install):
  finish onboarding, the paywall opens; close it: Home comes and the paywall does not flash again.
- *(106)* **Ten's records**: «перевёл 50 000 на депозит» gives a transfer card to the deposit,
  «снял 20 000 с депозита» one from it; an expense named with one of your subcategories lands in that
  subcategory after Save.
- *(106)* **Trial offer on Home**: on a fresh install with an Apple ID that never had Pro, add 10
  records a day after onboarding: the card shows under the history card; «Попробовать бесплатно»
  opens the paywall; ✕ or the button removes it for good. With Pro it never shows.

## Submission checklist

1. **Ten's server is deployed** with prompt 2026-12-14.2, the `trial_offer` gate and the new
   counters: done on 2026-12-15 from `main` `0d67dd4`.
2. **CI is green** on the commit of the build, then the TestFlight build (105 is there; 106 from
   `main` if picked).
3. **The phone checks above**, on that build.
4. **What's New** in the 14 blocks, then `prepare-version --version 1.12 --build <n>`.
5. **App Review notes**, in English, set from this block by
   `asc.py review-notes --version 1.12 --apply`:

```
New in 1.12:

Ten, the in-app assistant, now answers some questions with cards: a bar of where the money went, two periods compared with the categories that changed most, an amount with its trend line, the payments ahead by date, the person's savings goals (a tap opens the goal) and a calendar of the days with the most spending. To try: ask Ten "Where did my money go in October?" or "What payments are coming up?". The cards are built on the phone from the person's own records; nothing is saved by them.

Ten can now prepare a transfer to or from a deposit and an expense in a subcategory. As before, nothing Ten prepares is saved until the person taps Save on its card, and Undo puts it back.

A card "Try Tenra Pro free" may show on Home once the app is in use (ten records, or a week with three), only for people who never had Tenra Pro, once; its button opens the same paywall as Settings, and the close button removes it for good.

The trial offer at the end of onboarding no longer appears twice.

The assistant answers through Claude by Anthropic only after the person turns cloud answers on in the consent screen shown before the first question (Settings > Assistant has the same switch and screen).

Tenra Pro features can be tried with a sandbox purchase on the paywall: Settings, the "Get Tenra Pro" button at the top. Personal debts, loans, deposits and assets are Pro only; goals are free.

Anonymous usage statistics: the app counts how far people get (onboarding steps, the first visit of each screen, the number of own records in ranges, the paywall shown, a trial started, the days a person comes back, how Ten's answers end) and sends the counts to Tenra's own server with no identifier, and the same events, error reports and crash reports to PostHog under a random install id. No name, email, amounts, texts, names of categories or merchants, and no session replay. RevenueCat's anonymous app user id is joined to that random id so trials and renewals can be counted. It is on by default; Settings > Privacy > "Anonymous usage statistics" turns all of it off, and the privacy policy describes it. Nothing is used for tracking.
```

6. **One submission**, `asc.py prepare-review --version 1.12 --build <n> --submit`, only on the
   founder's word. Released after approval (`AFTER_APPROVAL`), as `prepare-version` sets.
7. **After release**: move this file to `archive/release-notes-1.12.md`, and the version's row in
   [promotion-plan.md](promotion-plan.md) §1 says it is in the store.

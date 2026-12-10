# Tenra 1.10: What's New and the checklist

1.9 is in the store since 2026-11-25 (build 93; its notes:
[archive/release-notes-1.9.md](archive/release-notes-1.9.md)). **The next version is 1.10**, out
early in December with the app's own usage counting (the founder's decision of 2026-11-25,
[plan-sales.md](plan-sales.md) §7). **Build 95** (in TestFlight since 2026-11-30, from main
`c90b95e`, DesignKit 8.22.3) replaces build 94 (2026-11-26, main `b766387d`, DesignKit 8.19.0),
which lacked «депозит» in ru and uk, the app's own support address and DesignKit 8.20-8.22; Ten's
server with `/v1/events` is deployed since 2026-11-26. **Submitted for review 2026-11-30 06:34
UTC** on the founder's word (`prepare-review --build 95 --submit`, `dd19979a`: the version with
build 95 and the retention message `trial-reminder`), released on approval; it must be in the store before 15.12, when the in-app event links to
`tenra://year-review`. The update the featuring nomination promises for the last week of
December is **1.11** (build 15.12, sent by 19.12, manual release on 26.12). What's New written
2026-11-30.

`prepare-version` (Actions → App Store Connect, [asc.md](asc.md)) pastes each block below into
App Store Connect; en-GB (search in Kazakhstan) carries ru's text. No em dashes (user rule).
`prepare-version` refuses notes whose title names another version.

## en-US

```
What's new in Tenra:
• Plan for January: the last page of your year in review now has a "Plan for January" button. Ten suggests January budgets from what you really spend, a rainy-day fund for the year if you have no goal yet, and the evening reminder if it's off. Nothing is saved until you tap Save. In the first days of January, Ten offers the plan on Home too.
• Ten's moments: Ten comes out over the app to celebrate with you when a goal is reached, a debt is settled, a loan is paid off, an asset sells at a profit, a month stays inside your budgets or the first payment records itself. Turn them off in Settings › Assistant › Ten's moments.
• Ten's wardrobe opens new things when you come back to the app and when you reach a goal, shows how close you are to a locked one ("4 of 7") and puts a dot on the hanger when something new is waiting. On Home, Ten is proud of a week much cheaper than the one before, and Ten fills with light while a statement is read or a backup is restored.
• "Not right" under Ten's answer: pick what was wrong, and the developer gets your question and Ten's reply to make Ten better.
• Tenra now counts how far people get in the app, anonymously: no identifier, no amounts, no names, on Tenra's own server. Turn it off in Settings › Privacy › Anonymous usage statistics.
```

## ru

```
Что нового в Tenra:
• План на январь: на последней странице итогов года появилась кнопка «План на январь». Тэн предложит бюджеты на январь по вашим настоящим тратам, подушку безопасности на год, если целей ещё нет, и вечернее напоминание, если оно выключено. Ничего не сохранится, пока вы не нажмёте «Сохранить». В первые дни января Тэн предложит план и на Главной.
• Моменты Тэна: Тэн выходит поверх приложения, чтобы порадоваться вместе с вами: цель достигнута, долг закрыт, кредит выплачен, актив продан с прибылью, месяц прошёл в рамках бюджетов или первый платёж записался сам. Выключаются в Настройках › Ассистент › «Моменты Тэна».
• Гардероб Тэна открывает новые вещи, когда вы возвращаетесь в приложение и когда достигаете цели, показывает, сколько осталось до закрытой вещи («4 из 7»), и ставит точку на вешалке, когда вас ждёт новое. На Главной Тэн гордится неделей, которая вышла намного дешевле прошлой, а пока читается выписка или восстанавливается резервная копия, Тэн наполняется светом.
• «Не то» под ответом Тэна: выберите, что не так, и разработчик получит ваш вопрос и ответ Тэна, чтобы Тэн стал лучше.
• Tenra теперь анонимно считает, как далеко люди проходят в приложении: без идентификатора, без сумм и названий, на собственном сервере Tenra. Выключается в Настройках › Конфиденциальность › «Анонимная статистика использования».
```

## en-GB

```
Что нового в Tenra:
• План на январь: на последней странице итогов года появилась кнопка «План на январь». Тэн предложит бюджеты на январь по вашим настоящим тратам, подушку безопасности на год, если целей ещё нет, и вечернее напоминание, если оно выключено. Ничего не сохранится, пока вы не нажмёте «Сохранить». В первые дни января Тэн предложит план и на Главной.
• Моменты Тэна: Тэн выходит поверх приложения, чтобы порадоваться вместе с вами: цель достигнута, долг закрыт, кредит выплачен, актив продан с прибылью, месяц прошёл в рамках бюджетов или первый платёж записался сам. Выключаются в Настройках › Ассистент › «Моменты Тэна».
• Гардероб Тэна открывает новые вещи, когда вы возвращаетесь в приложение и когда достигаете цели, показывает, сколько осталось до закрытой вещи («4 из 7»), и ставит точку на вешалке, когда вас ждёт новое. На Главной Тэн гордится неделей, которая вышла намного дешевле прошлой, а пока читается выписка или восстанавливается резервная копия, Тэн наполняется светом.
• «Не то» под ответом Тэна: выберите, что не так, и разработчик получит ваш вопрос и ответ Тэна, чтобы Тэн стал лучше.
• Tenra теперь анонимно считает, как далеко люди проходят в приложении: без идентификатора, без сумм и названий, на собственном сервере Tenra. Выключается в Настройках › Конфиденциальность › «Анонимная статистика использования».
```

## de-DE

```
Neu in Tenra:
• Plan für Januar: Die letzte Seite Ihres Jahresrückblicks hat jetzt die Taste „Plan für Januar“. Ten schlägt Budgets für Januar nach Ihren tatsächlichen Ausgaben vor, einen Notgroschen fürs Jahr, wenn Sie noch kein Ziel haben, und die Abenderinnerung, wenn sie aus ist. Nichts wird gespeichert, bevor Sie auf Speichern tippen. In den ersten Januartagen bietet Ten den Plan auch in der Übersicht an.
• Tens Momente: Ten erscheint über der App und freut sich mit Ihnen, wenn ein Ziel erreicht, eine Schuld beglichen, ein Kredit abbezahlt oder etwas mit Gewinn verkauft ist, wenn ein Monat im Budget bleibt oder sich die erste Zahlung von selbst einträgt. Ausschalten unter Einstellungen › Assistent › Tens Momente.
• Tens Garderobe öffnet Neues, wenn Sie in die App zurückkehren und wenn Sie ein Ziel erreichen, zeigt, wie nah Sie einem gesperrten Teil sind („4 von 7“), und setzt einen Punkt auf den Kleiderbügel, wenn etwas Neues wartet. In der Übersicht ist Ten stolz auf eine Woche, die viel günstiger war als die vorige, und Ten füllt sich mit Licht, während ein Kontoauszug gelesen oder ein Backup wiederhergestellt wird.
• „Nicht richtig“ unter Tens Antwort: Wählen Sie, was nicht stimmte, und der Entwickler erhält Ihre Frage und Tens Antwort, um Ten besser zu machen.
• Tenra zählt jetzt anonym, wie weit Menschen in der App kommen: ohne Kennung, ohne Beträge und Namen, auf Tenras eigenem Server. Ausschalten unter Einstellungen › Datenschutz › Anonyme Nutzungsstatistik.
```

## es-ES

```
Novedades en Tenra:
• Plan para enero: la última página de tu resumen del año ahora tiene el botón «Plan para enero». Ten te propone presupuestos para enero según lo que gastas de verdad, un fondo para imprevistos del año si aún no tienes una meta y el recordatorio de la noche si está desactivado. No se guarda nada hasta que tocas Guardar. En los primeros días de enero, Ten también te ofrece el plan en Inicio.
• Momentos de Ten: Ten aparece sobre la app para celebrarlo contigo cuando alcanzas una meta, saldas una deuda, terminas de pagar un préstamo, vendes algo con ganancia, un mes queda dentro de tus presupuestos o el primer pago se registra solo. Desactívalos en Ajustes › Asistente › Momentos de Ten.
• El armario de Ten desbloquea cosas nuevas cuando vuelves a la app y cuando alcanzas una meta, muestra cuánto te falta para una bloqueada («4 de 7») y pone un punto en la percha cuando hay algo nuevo. En Inicio, Ten presume de una semana mucho más barata que la anterior, y se llena de luz mientras se lee un extracto o se restaura una copia de seguridad.
• «No es eso» bajo la respuesta de Ten: elige qué falló y el desarrollador recibirá tu pregunta y la respuesta de Ten para mejorarlo.
• Tenra ahora cuenta de forma anónima hasta dónde llega la gente en la app: sin identificador, sin importes ni nombres, en el servidor propio de Tenra. Desactívalo en Ajustes › Privacidad › Estadísticas de uso anónimas.
```

## es-MX

```
Novedades en Tenra:
• Plan para enero: la última página de tu resumen del año ahora tiene el botón «Plan para enero». Ten te propone presupuestos para enero según lo que gastas de verdad, un fondo de emergencia para el año si todavía no tienes una meta y el recordatorio de la noche si está desactivado. No se guarda nada hasta que tocas Guardar. En los primeros días de enero, Ten también te ofrece el plan en Inicio.
• Momentos de Ten: Ten aparece sobre la app para celebrarlo contigo cuando alcanzas una meta, liquidas una deuda, terminas de pagar un préstamo, vendes algo con ganancia, un mes queda dentro de tus presupuestos o el primer pago se registra solo. Desactívalos en Ajustes › Asistente › Momentos de Ten.
• El clóset de Ten desbloquea cosas nuevas cuando regresas a la app y cuando alcanzas una meta, muestra cuánto te falta para una bloqueada («4 de 7») y pone un punto en el gancho cuando hay algo nuevo. En Inicio, Ten presume una semana mucho más barata que la anterior, y se llena de luz mientras se lee un estado de cuenta o se restaura un respaldo.
• «No es eso» debajo de la respuesta de Ten: elige qué falló y el desarrollador recibirá tu pregunta y la respuesta de Ten para mejorarlo.
• Tenra ahora cuenta de forma anónima hasta dónde llega la gente en la app: sin identificador, sin montos ni nombres, en el servidor propio de Tenra. Desactívalo en Ajustes › Privacidad › Estadísticas de uso anónimas.
```

## fr-FR

```
Nouveautés de Tenra :
• Plan pour janvier : la dernière page de votre bilan de l’année a désormais un bouton « Plan pour janvier ». Ten vous propose des budgets pour janvier d’après vos vraies dépenses, une épargne de précaution pour l’année si vous n’avez pas encore d’objectif, et le rappel du soir s’il est désactivé. Rien n’est enregistré tant que vous n’avez pas touché Enregistrer. Dans les premiers jours de janvier, Ten propose aussi le plan sur l’Accueil.
• Les moments de Ten : Ten apparaît par-dessus l’app pour fêter avec vous un objectif atteint, une dette réglée, un crédit remboursé, une vente avec profit, un mois resté dans vos budgets ou le premier paiement enregistré tout seul. Désactivez-les dans Réglages › Assistant › Les moments de Ten.
• La garde-robe de Ten débloque des nouveautés quand vous revenez dans l’app et quand vous atteignez un objectif, montre où vous en êtes pour un accessoire verrouillé (« 4 sur 7 ») et met un point sur le cintre quand quelque chose de nouveau vous attend. Sur l’Accueil, Ten est fier d’une semaine bien moins chère que la précédente, et il s’illumine pendant la lecture d’un relevé ou la restauration d’une sauvegarde.
• « Pas ça » sous la réponse de Ten : choisissez ce qui n’allait pas, et le développeur reçoit votre question et la réponse de Ten pour l’améliorer.
• Tenra compte désormais, de façon anonyme, jusqu’où les gens vont dans l’app : sans identifiant, sans montants ni noms, sur le serveur de Tenra. Désactivez-le dans Réglages › Confidentialité › Statistiques d’utilisation anonymes.
```

## fr-CA

```
Nouveautés de Tenra :
• Plan pour janvier : la dernière page de votre bilan de l’année a maintenant un bouton « Plan pour janvier ». Ten vous propose des budgets pour janvier d’après vos vraies dépenses, un fonds d’urgence pour l’année si vous n’avez pas encore d’objectif, et le rappel du soir s’il est désactivé. Rien n’est enregistré tant que vous n’avez pas touché Enregistrer. Dans les premiers jours de janvier, Ten propose aussi le plan sur l’Accueil.
• Les moments de Ten : Ten apparaît par-dessus l’app pour fêter avec vous un objectif atteint, une dette réglée, un prêt remboursé, une vente avec profit, un mois resté dans vos budgets ou le premier paiement enregistré tout seul. Désactivez-les dans Réglages › Assistant › Les moments de Ten.
• La garde-robe de Ten débloque des nouveautés quand vous revenez dans l’app et quand vous atteignez un objectif, montre où vous en êtes pour un accessoire verrouillé (« 4 sur 7 ») et met un point sur le cintre quand quelque chose de nouveau vous attend. Sur l’Accueil, Ten est fier d’une semaine bien moins chère que la précédente, et il s’illumine pendant la lecture d’un relevé ou la restauration d’une sauvegarde.
• « Pas ça » sous la réponse de Ten : choisissez ce qui n’allait pas, et le développeur reçoit votre question et la réponse de Ten pour l’améliorer.
• Tenra compte maintenant, de façon anonyme, jusqu’où les gens vont dans l’app : sans identifiant, sans montants ni noms, sur le serveur de Tenra. Désactivez-le dans Réglages › Confidentialité › Statistiques d’utilisation anonymes.
```

## tr

```
Tenra'daki yenilikler:
• Ocak planı: Yıl özetinin son sayfasında artık "Ocak planı" düğmesi var. Ten, gerçek harcamalarına göre ocak bütçeleri, henüz bir hedefin yoksa yıl için bir acil durum fonu ve kapalıysa akşam hatırlatıcısını önerir. Kaydet'e dokunana kadar hiçbir şey kaydedilmez. Ocak ayının ilk günlerinde Ten planı Ana Sayfa'da da önerir.
• Ten'in anları: Bir hedefe ulaştığında, bir borcu kapattığında, bir krediyi bitirdiğinde, bir şeyi kârla sattığında, bir ay bütçelerinin içinde kaldığında ya da ilk ödeme kendiliğinden kaydedildiğinde Ten uygulamanın üstüne çıkıp seninle kutlar. Kapatmak için: Ayarlar › Asistan › Ten'in anları.
• Ten'in gardırobu, uygulamaya döndüğünde ve bir hedefe ulaştığında yeni şeyler açar, kilitli bir parçaya ne kadar kaldığını gösterir ("4/7") ve yeni bir şey seni beklerken askıya bir nokta koyar. Ana Sayfa'da Ten bir öncekinden çok daha ucuz geçen bir haftayla gurur duyar, bir ekstre okunurken ya da bir yedek geri yüklenirken de ışıkla dolar.
• Ten'in cevabının altında "Bu değil": neyin yanlış olduğunu seç, geliştirici sorunu ve Ten'in cevabını alsın, Ten daha iyi olsun.
• Tenra artık insanların uygulamada ne kadar ilerlediğini anonim olarak sayıyor: kimlik yok, tutar ve ad yok, Tenra'nın kendi sunucusunda. Kapatmak için: Ayarlar › Gizlilik › Anonim kullanım istatistikleri.
```

## pt-BR

```
Novidades no Tenra:
• Plano para janeiro: a última página da sua retrospectiva do ano agora tem o botão "Plano para janeiro". O Ten sugere orçamentos para janeiro com base no que você realmente gasta, uma reserva de emergência para o ano se você ainda não tem uma meta e o lembrete da noite se ele estiver desligado. Nada é salvo até você tocar em Salvar. Nos primeiros dias de janeiro, o Ten também oferece o plano no Início.
• Momentos do Ten: o Ten aparece sobre o app para comemorar com você quando uma meta é alcançada, uma dívida é quitada, um empréstimo é quitado, algo é vendido com lucro, um mês fica dentro dos orçamentos ou o primeiro pagamento se registra sozinho. Desative em Ajustes › Assistente › Momentos do Ten.
• O guarda-roupa do Ten libera coisas novas quando você volta ao app e quando alcança uma meta, mostra quanto falta para um item bloqueado ("4 de 7") e coloca um ponto no cabide quando há algo novo. No Início, o Ten fica orgulhoso de uma semana bem mais barata que a anterior, e se enche de luz enquanto um extrato é lido ou um backup é restaurado.
• "Não é isso" embaixo da resposta do Ten: escolha o que deu errado, e o desenvolvedor recebe sua pergunta e a resposta do Ten para melhorá-lo.
• O Tenra agora conta, de forma anônima, até onde as pessoas chegam no app: sem identificador, sem valores nem nomes, no servidor próprio do Tenra. Desative em Ajustes › Privacidade › Estatísticas de uso anônimas.
```

## it

```
Novità in Tenra:
• Piano per gennaio: l’ultima pagina del tuo riepilogo dell’anno ora ha il pulsante «Piano per gennaio». Ten ti propone i budget di gennaio in base a quello che spendi davvero, un fondo di emergenza per l’anno se non hai ancora un obiettivo e il promemoria serale se è spento. Non si salva nulla finché non tocchi Salva. Nei primi giorni di gennaio Ten ti propone il piano anche nella Home.
• I momenti di Ten: Ten compare sopra l’app per festeggiare con te quando raggiungi un obiettivo, saldi un debito, estingui un prestito, vendi qualcosa con profitto, un mese resta nei budget o il primo pagamento si registra da solo. Si disattivano in Impostazioni › Assistente › I momenti di Ten.
• Il guardaroba di Ten sblocca cose nuove quando torni nell’app e quando raggiungi un obiettivo, mostra quanto ti manca per un oggetto bloccato («4 su 7») e mette un punto sulla gruccia quando c’è qualcosa di nuovo. Nella Home Ten è fiero di una settimana molto più economica della precedente, e si riempie di luce mentre si legge un estratto conto o si ripristina un backup.
• «Non è questo» sotto la risposta di Ten: scegli cosa non andava e lo sviluppatore riceve la tua domanda e la risposta di Ten, per migliorarlo.
• Tenra ora conta in modo anonimo fin dove arrivano le persone nell’app: senza identificativo, senza importi né nomi, sul server di Tenra. Si disattiva in Impostazioni › Privacy › Statistiche d’uso anonime.
```

## uk

```
Що нового в Tenra:
• План на січень: на останній сторінці підсумків року з’явилася кнопка «План на січень». Тен запропонує бюджети на січень за вашими справжніми витратами, подушку безпеки на рік, якщо цілей ще немає, і вечірнє нагадування, якщо його вимкнено. Нічого не збережеться, доки ви не натиснете «Зберегти». У перші дні січня Тен запропонує план і на Головній.
• Моменти Тена: Тен виходить поверх застосунку, щоб порадіти разом із вами: мету досягнуто, борг закрито, кредит виплачено, актив продано з прибутком, місяць минув у межах бюджетів або перший платіж записався сам. Вимикаються в Налаштуваннях › Асистент › «Моменти Тена».
• Гардероб Тена відкриває нові речі, коли ви повертаєтеся в застосунок і коли досягаєте мети, показує, скільки лишилося до закритої речі («4 з 7»), і ставить крапку на вішаку, коли на вас чекає нове. На Головній Тен пишається тижнем, що вийшов набагато дешевшим за попередній, а поки читається виписка чи відновлюється резервна копія, Тен наповнюється світлом.
• «Не те» під відповіддю Тена: оберіть, що не так, і розробник отримає ваше питання й відповідь Тена, щоб Тен став кращим.
• Tenra тепер анонімно рахує, як далеко люди проходять у застосунку: без ідентифікатора, без сум і назв, на власному сервері Tenra. Вимикається в Налаштуваннях › Конфіденційність › «Анонімна статистика використання».
```

## ja

```
Tenraの新機能:
• 1月のプラン：1年の振り返りの最後のページに「1月のプラン」ボタンが加わりました。テンが実際の支出をもとに1月の予算を提案し、目標がまだなければ1年分の緊急資金を、夜のリマインダーがオフならそのオンも提案します。「保存」をタップするまで何も保存されません。1月の最初の数日は、ホームでもテンがプランを提案します。
• テンの瞬間：目標を達成したとき、貸し借りを精算したとき、ローンを完済したとき、利益が出て売却したとき、1か月を予算内で過ごせたとき、初めての支払いが自動で記録されたとき、テンがアプリの上に現れて一緒にお祝いします。設定 › アシスタント › テンの瞬間 でオフにできます。
• テンのワードローブは、アプリに戻ったときや目標を達成したときに新しいアイテムが開き、ロック中のアイテムまであとどれくらいか（「4/7」）を表示し、新しいものがあるとハンガーに点が付きます。ホームでは前の週よりずっと安く済んだ週をテンが誇らしげに伝え、明細書の読み込み中やバックアップの復元中にはテンが光で満ちていきます。
• テンの回答の下にある「違う」：何が違ったかを選ぶと、質問とテンの回答が開発者に届き、テンの改善に役立ちます。
• Tenraは、アプリがどこまで使われているかを匿名で数えるようになりました。識別子なし、金額や名前なし、Tenra独自のサーバーで集計します。設定 › プライバシー › 匿名の利用統計 でオフにできます。
```

## ko

```
Tenra의 새로운 기능:
• 1월 계획: 연말 결산의 마지막 페이지에 "1월 계획" 버튼이 생겼어요. 텐이 실제 지출을 바탕으로 1월 예산을 제안하고, 목표가 아직 없으면 한 해 비상금을, 저녁 알림이 꺼져 있으면 알림 켜기도 제안해요. 저장을 누르기 전에는 아무것도 저장되지 않아요. 1월 초에는 홈에서도 텐이 계획을 제안해요.
• 텐의 순간: 목표를 달성하거나, 빚을 정산하거나, 대출을 상환하거나, 이익을 보고 팔거나, 한 달을 예산 안에서 보내거나, 첫 결제가 자동으로 기록되면 텐이 앱 위에 나타나 함께 축하해요. 설정 › 어시스턴트 › 텐의 순간에서 끌 수 있어요.
• 텐의 옷장은 앱에 돌아올 때와 목표를 달성할 때 새 아이템이 열리고, 잠긴 아이템까지 얼마나 남았는지("4/7") 보여 주며, 새로운 게 있으면 옷걸이에 점이 표시돼요. 홈에서는 지난주보다 훨씬 적게 쓴 주를 텐이 뿌듯해하고, 명세서를 읽거나 백업을 복원하는 동안 텐이 빛으로 채워져요.
• 텐의 답변 아래 "이게 아니에요": 무엇이 잘못됐는지 고르면 질문과 텐의 답변이 개발자에게 전달되어 텐을 개선하는 데 쓰여요.
• 이제 Tenra는 사람들이 앱을 어디까지 사용하는지 익명으로 집계해요. 식별자도, 금액이나 이름도 없이 Tenra 자체 서버에서요. 설정 › 개인정보 보호 › 익명 사용 통계에서 끌 수 있어요.
```

## In this version (in `main`)

- **The plan for January** ([plan-release-1.9.md](plans/plan-release-1.9.md) §4): Ten's message on Home
  on 1-5 January and "Plan for January" on the year review's last page open Ten's chat; Ten
  drafts January's budgets from what is really spent, a rainy-day goal for the year when there is
  none, and the evening reminder when it is off. The rule is on the server since 2026-11-25, so a
  question in words gets the plan in 1.9 too.
- **"Депозит", not "вклад"** (the founder's decision of 2026-11-26, [localization.md](localization.md)
  Terms): the deposit screen's day-count hint and the empty deposits state in ru and uk. The
  retention message `trial-reminder` says "депозиты" in ru, en-GB and uk: its new version waits in
  App Store Connect and goes to review with 1.10 (`prepare-review` adds it).
- **Support e-mail is the app's own** (`SupportContact.email`, the founder's decision of
  2026-11-26): the rating survey's "not really" and the database error screen write to
  tenraapp@gmail.com, as the support, privacy and terms pages already do.
- **The year review opens from the App Store** ([domains/intents.md](domains/intents.md)): the
  in-app event "Your year in Tenra" (from 15 December) links to `tenra://year-review`, which
  opens the year review over the whole app; 1.9 only opens the app. 1.10 must be in the store
  before 15 December.
- **"Не то" under Ten's answer** ([domains/assistant.md](domains/assistant.md) §7): the person
  sends the developer what was wrong, with the question and Ten's words (no figures from the
  cards). The server takes it since 2026-11-25.

- **The ✕ in onboarding leads to a ready app** (the founder's decision 2026-11-25, after the
  funnel of 11-24.11): the typed account or a card with no money in the chosen currency, and the
  picked categories (all when none is), so the first expense is one tap away; and the anonymous
  attribute `onboarding_step` (the furthest screen) to see where people leave onboarding.

- **Ten's moments** ([domains/assistant.md](domains/assistant.md) §9): Ten comes out over the
  app when a goal is reached, a debt settled, a loan paid off, an asset sold at a profit, last
  month stayed inside the budgets, or the first payment recorded itself; Settings › Assistant ›
  "Ten's moments" turns them off. DesignKit 8.18.0.
- **Anonymous usage statistics** ([domains/analytics.md](domains/analytics.md)): the app counts
  how far people get (setup steps, first visits, records, reminder, paywall, trial, return days)
  without any identifier, on Tenra's own server; Settings › Privacy turns it off (and Ten's
  answer labels with it). The privacy policy says so.
- **Ten's wardrobe and faces** ([domains/assistant.md](domains/assistant.md) §6, §9): accessories
  open on every return to the app and right after a first goal or a goal reached (the taqiya on
  Nauryz without a visit to the wardrobe); a dot on the hanger while something new is open; a
  locked accessory shows the current run ("4 of 7"). On Home Ten celebrates a month inside the
  budgets and is proud of a week much cheaper than the one before. Ten fills with light while a
  statement's pages are read on the Import tab and while a backup is restored from Settings.
- **DesignKit 8.19.0 → 8.22.3** (not in What's New): Ten's creature reads clearly on a white page,
  its thinking rings carry comets, its listening rides two waves, a small avatar shows its dots;
  every ambient loop (Ten, aurora, shimmer, typing dots) stops while scrolled out of sight; text
  in the accent is the accent made readable; Tenra passes its own income and transfer colours to
  the money components (`DesignKitBridge.swift`), the net worth donut names them.

## Phone checks

On build 95: build 94 lacks «депозит», the app's support address and DesignKit 8.20-8.22.

- **"Plan for January"**: Settings → About → Diagnostics → the year review preview → its last
  page: the button closes the review and opens Ten's chat with "Составь мне план на январь";
  Ten's reply drafts budgets (and a goal when there is none, the reminder when it is off), each
  with its card; nothing is saved before Save. The message on Home cannot be seen before
  1 January (no date override): the button is its check.
- **"Не то"**: under the latest answer of Ten (not under a record drafted on the phone, not during
  the feedback talk); the sheet's four reasons, the preview with Ten's bold drawn, Send: the
  message arrives in Telegram with the reason, the question, Ten's words and the prompt version;
  the button then reads "Передано разработчику".

- **The ✕ in onboarding** (Settings → Diagnostics → reset onboarding, or a fresh install): the ✕
  on the currency, account and categories steps lands on Home with one account ("Карта", or the
  name typed) and the starting categories; a first expense saves at once. Run again with an
  account already there: no second account.

- **Ten's moments**: a contribution that reaches a goal: Ten over the screen (the sheet gone
  first), confetti, "Цель достигнута", "Отлично" closes, a tap outside and a swipe down too;
  touches reach the app after. Settling a debt, the last loan payment, selling an asset above its
  price: the same. With "Моменты Тэна" off: only the screen's confetti. Check over a sheet and the
  tab bar, VoiceOver (focus, the line, escape), dark mode.

- **Usage statistics**: a fresh install (or reset onboarding on a test phone): go through
  onboarding, record an expense, open the paywall and close it, leave the app; a day later
  Actions → Assistant server → `app-stats` with `days` 7 shows the install week with
  `installed`, the onboarding steps, `entries:1` and the paywall. Settings › Privacy: the switch
  "Анонимная статистика использования" is on; off, nothing more is counted.
- **Ten's wardrobe**: a new goal, then the assistant's tab: a dot on the hanger at once; the
  wardrobe shows the party hat open; back on the tab, no dot. A locked pair of sunglasses reads
  "7 дней подряд с записью · N из 7" with today's run. VoiceOver on the hanger: "Гардероб Тэна,
  есть новое" while the dot shows.
- **Ten at work**: the Import tab with a statement of several pages: Ten fills with light page
  by page under "Page N of M"; Settings › Backups › restore one: Ten in the panel fills in three
  steps. Dark mode for both.
- **DesignKit 8.22**: Ten in light mode on the assistant's tab and on Home: the dots read on
  white; while Ten thinks, comets run round the rings; the voice input's listening waves. Scroll
  Home so Ten's card leaves the screen and back: Ten moves again, nothing hangs (8.22.0's gate
  hung a screen, fixed in 8.22.2). Links and text buttons in the accent read darker than before;
  Analytics: the net worth donut and the cash flow card keep Tenra's income green and transfer
  cyan; a loan's schedule marks paid rows in the same green. Light and dark.
- **«Депозит»** (ru): a deposit's day-count hint and the empty deposits list say «депозит», not
  «вклад».

## Submission checklist

1. ~~**CI green**, then a TestFlight build of 1.10.~~ Done 2026-11-30: build 95 from main
   `c90b95e`, VALID and in internal testing (build 94 of 26.11 is superseded).
2. **The phone checks above**, on build 95. Not done before sending: the founder sent 1.10 on
   2026-11-30 without them; they stay to do on build 95 or the version from the store.
3. ~~**What's New** above, then `prepare-version --version 1.10 --build 95`.~~ Done 2026-11-30:
   version 1.10 created (released after approval), all 14 storefronts updated, build 95 selected.
4. **App Privacy** in App Store Connect (the founder, only the web form): Usage Data › Product
   Interaction, Analytics, not linked, not tracking ([plan-usage-events.md](plans/plan-usage-events.md)
   Task 5 step 4; no change expected). Not confirmed before sending.
5. **App Review notes**, in English, set from this block by
   `asc.py review-notes --version 1.10 --apply` (set 2026-11-30):

```
New in 1.10, Ten's moments: when a savings goal is reached (Finances > Goals: add a goal, then a contribution that reaches its target; goals are free), a personal debt is settled, a loan's last payment is made, an asset is sold above its price, a month ends inside every budget, or the first payment records itself through the Shortcuts automation, Ten (the assistant's character) appears over the app with confetti and one line; "Great" or a tap outside closes it. Settings > Assistant > "Ten's moments" turns them off.

Plan for January: the last page of the year in review has a "Plan for January" button that opens Ten's chat with that request. Ten answers with draft cards (January budgets, a savings goal, the evening reminder), and nothing is saved until the person taps Save on a card. The year in review shows from 15 December to 31 January; in test builds (TestFlight and App Review) it opens any day from Settings > About > Diagnostics > Year in review > Preview. The in-app event "Your year in Tenra" links to tenra://year-review, which opens the review from 15 December; before that date the link only opens the app.

"Not right" under Ten's latest answer opens a sheet with four reasons; Send passes the reason, the question and Ten's reply text (no figures from the cards) to the developer.

Anonymous usage statistics: the app counts how far people get (onboarding steps, the first visit of each screen, the number of own records in ranges, the paywall shown, a trial started, the days a person comes back) and sends the counts in batches to Tenra's own server, with no identifier of the person, the install or the device, and no amounts, texts, names or region. It is on by default; Settings > Privacy > "Anonymous usage statistics" turns it off, and the privacy policy describes it. This matches the App Privacy label (Usage Data, Product Interaction, Analytics, not linked to the user, not used for tracking). There is no third-party analytics SDK.

The assistant answers through Claude by Anthropic only after the person turns cloud answers on in the consent screen shown before the first question (Settings > Assistant has the same switch and screen). Nothing Ten prepares is saved until the person taps Save or Delete on its card, and Undo puts it back.

Bank notification capture uses the Shortcuts personal automation "When I get a notification from an app" (iOS 27), which runs the Tenra action "Log a bank notification". To try it without a bank app: create a shortcut with that action, set Text to "Card ending 4321 was charged $25.00 at COFFEE SHOP" and App to "My Bank", and run it. Apple Pay capture uses the Shortcuts "Wallet" automation; to try it without a payment, create a shortcut with the Tenra action "Log an Apple Pay payment", fill in an amount and a merchant and run it. The setup guides are in Settings > Siri & Shortcuts.

Tenra Pro features can be tried with a sandbox purchase on the paywall: Settings, the "Get Tenra Pro" button at the top. Personal debts, loans and assets are Pro only; goals are free.
```

6. **One submission**: `asc.py prepare-review --version 1.10` (it adds the retention message
   `trial-reminder`'s new version with «депозиты»); the founder sends it, or `--submit` on the
   founder's word. Released on approval (the 26.12 update is 1.11). Sent 2026-11-30 06:34 UTC with
   `--submit` on the founder's word: 2 of 2 items (the version with build 95 and `trial-reminder`),
   submission `dd19979a`.
7. **Ten's guide** (`server/assistant/src/prompt.ts`) once 1.10 is in the store: the plan button
   in the year review, the message of 1-5 January, "Не то".
8. **A week after release**: the first `app-stats` run ([plan-usage-events.md](plans/plan-usage-events.md)
   Task 5 step 5).

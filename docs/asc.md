# App Store Connect и TestFlight из облака

Как Claude в облачной сессии (без Mac) отправляет сборки в TestFlight, смотрит App Store Connect и
ведёт кампании Apple Ads.
Устроено как в Dalada: ключ App Store Connect API живёт в секретах, а не в чате и не в репозитории.

| Что | Где работает | Как запускается |
|---|---|---|
| Сборка → App Store Connect → TestFlight | GitHub Actions, `.github/workflows/testflight.yml` | Actions → TestFlight → Run workflow, или Claude через GitHub API |
| Ждать обработки сборки, таблица сборок | второй job того же workflow | сам после загрузки |
| Версии, сборки, встроенные покупки, отзывы, доступность в странах (статус DSA в ЕС), сбои из TestFlight | GitHub Actions, `.github/workflows/asc.yml` | Actions → App Store Connect → Run workflow (выбрать команду) |
| Создать версию в App Store, вставить What's New из `docs/release-notes.md` (заметки версии, которая готовится) во все локали, выбрать сборку после обработки (на ревью не отправляет) | GitHub Actions, `.github/workflows/asc.yml` | Actions → App Store Connect → `prepare-version`, поля `version` и `build`; или Claude через GitHub API |
| Специальные страницы продукта и тест страницы (скриншоты, промо-текст, ключевые слова) из `appstore/product-pages.json` | GitHub Actions, `.github/workflows/asc.yml` | `push-custom-pages`, `push-experiment` (поле `args`: `--submit`, `--start`) |
| Выдать или забрать Tenra Pro (`pro`) одному покупателю, посмотреть, что о нём знает RevenueCat | GitHub Actions, `.github/workflows/revenuecat.yml`, секрет `REVENUECAT_SECRET_KEY` | Actions → RevenueCat: `grant` / `revoke` / `status`, `app_user_id`, `days`; id в логе скрыт |
| Пейволлы RevenueCat: прочитать, отрисовать, поправить черновик, опубликовать | из любой облачной сессии: `.github/workflows/revenuecat-mcp.yml` и `appstore/rc_mcp.py` (инструменты MCP `mcp.revenuecat.ai` из Actions). Ключ: поле `key`, по умолчанию `metrics` (`REVENUECAT_METRICS_KEY`, ключ v2: MCP с ним читает и правит пейволлы и offering, проверено 21.12.2026); `mcp` берёт `REVENUECAT_MCP_KEY`, если его заведут отдельно; v1-ключ `secret` для MCP не годится. `action`: `tools` (список инструментов и их полей), `call` (`tool` и `args` JSON), `batch` (`file`: JSON-список `{tool, arguments}` в ветке, запуск с `ref` этой ветки). `edit-paywall-ai` асинхронный: скрипт сам ждёт задачу (`get-paywall-ai-task`) | Тексты пейволлов публичны, поэтому лог открытый; картинки `render-paywall-screenshot` идут в лог строками `B64 <файл> …` (артефакты из облачной сессии не скачать), длинная картинка иногда теряет строку: отрисовать ещё раз. Cloudflare не пускает User-Agent Python по умолчанию, у скрипта свой. Правило каждой правки пейволла: все 18 копий ([promotion-plan.md](promotion-plan.md) §2) |
| Пробные, подписки, MRR, выручка из графиков RevenueCat (для §6 [promotion-plan.md](promotion-plan.md)) | из любой облачной сессии: `.github/workflows/revenuecat.yml`, действие `metrics` с полем `seal_to` (зашифрованный запуск, ниже), `appstore/rc_metrics.py`, секрет `REVENUECAT_METRICS_KEY` (секретный ключ API v2 только на чтение Charts & Metrics; создаёт основатель: RevenueCat → проект → API keys → New secret key, V2, Charts & Metrics: Read only, остальное No access). `args`: `--days 14`, `--resolution week`, `--charts trials_new,mrr`, `--segment country`. Иначе: локальная сессия Claude Code с плагином RevenueCat (MCP), проект `proj3c40e272`; из облака: окружение «Tenra» (с 10.11.2026), в нём ключ API v2 для `mcp.revenuecat.ai` подставляет прокси, вызовы JSON-RPC через `curl` (`initialize`, взять заголовок `Mcp-Session-Id`, дальше `tools/call`; пейволлы: `get-paywall`, `render-paywall-screenshot`, `edit-paywall-ai`, `publish-paywall`). В окружении Default ключа нет | Claude вызывает `get-chart-data` сам; установки берутся из ASC, New Customers и Active Users до 23.10 раздуты прогонами симулятора в CI |
| Исходные скриншоты стора на симуляторе без Mac | GitHub Actions, `.github/workflows/screenshots.yml` (macOS) | Actions → Screenshots: языки, `frames` = `all`, `cpp`, `ten`, `autocapture` или `home`; `art` рисует Тэна для шапки |
| Продажи и выручка по дням | облачная сессия Claude: `asc.yml` с командой `sales` и полем `seal_to` (зашифрованный запуск, ниже) или `appstore/asc.py`, если ключ есть в переменных окружения | Claude запускает сам |
| Apple Ads: кампании и группы, отчёт по ним, поисковые запросы, ключи, минус-слова; добавить минус-слова и ключи | GitHub Actions, `.github/workflows/ads.yml` (`appstore/ads.py`); с деньгами: тот же workflow с полем `seal_to` (зашифрованный запуск, ниже) | Actions → Apple Ads (выбрать команду); пишет только с `--apply` в `args`. Доступ настроен ([Apple Ads API](#apple-ads-api)); с 18.12.2026 все кампании на паузе |

Репозиторий Tenra публичный, поэтому логи Actions видны всем. Продажи и выручку `asc.py` в Actions
не показывает, траты, ставки и бюджеты Apple Ads `ads.py` тоже. Облачная сессия Claude видит их
через зашифрованный запуск: ключи остаются в секретах GitHub, а в лог попадает только шифр.

### Зашифрованный запуск (`seal_to`)

`ads.yml`, `asc.yml` и `revenuecat.yml` (`metrics`) принимают поле `seal_to`: открытый ключ сессии. С ним скрипт работает как вне
Actions (деньги, продажи и ключевые слова видны), весь его вывод уходит в файл, а в лог
попадают только строки `SEALED n/N …`: файл, зашифрованный этим ключом (AES-256-GCM, ключ AES
запечатан RSA-OAEP, RSA от 3072 бит; `appstore/seal.py`, тесты `python3 -I appstore/test_seal.py`).
Закрытый ключ остаётся в черновиках сессии и в репозиторий не попадает.

```bash
python3 -I appstore/seal.py keygen --out <черновики>/sealkey   # печатает открытый ключ для seal_to
# run_workflow ads.yml: command report, days 28, seal_to <ключ>; asc.yml: command sales, args --days 40, seal_to <ключ>
# revenuecat.yml: action metrics, args --days 14, seal_to <ключ>
# лог задания (get_job_logs, return_content) сохранить в файл, затем:
python3 -I appstore/seal.py open --key <черновики>/sealkey/seal-key.pem < job.log
```

`sales` в `asc.yml` работает только так: без `seal_to` скрипт отказывается. Workflow из ветки
запускается с `ref` этой ветки, секреты те же.

## Один раз: настройка

### 1. Ключ App Store Connect API

App Store Connect → **Users and Access** → **Integrations** → **App Store Connect API** →
**Team Keys** → «+».

- **Для сборок (GitHub):** роль **Admin**. Она нужна облачной подписи: Xcode сам создаёт
  сертификат и профиль. Ключ Dalada подходит, команда та же (SY2L2VMQP7), если у тебя сохранился
  его файл `.p8`. Иначе создай новый, например «GitHub Actions Tenra».
- **Для облачной сессии Claude:** лучше отдельный ключ, например «Claude cloud», с ролями
  **App Manager** и **Sales**. Так Claude видит приложение, сборки, отзывы и продажи, но не
  трогает сертификаты, пользователей и договоры. Можно взять и Admin-ключ, но лучше не давать
  больше, чем нужно.

У каждого ключа запиши **Issuer ID** (над таблицей ключей) и **Key ID**, затем **Download**:
файл `AuthKey_XXXXXXXXXX.p8` скачивается **только один раз**. Отозвать ключ можно там же, в любой
момент.

### 2. Секреты в GitHub (для сборок и workflow «App Store Connect»)

github.com/DKLapps/Tenra → **Settings** → **Secrets and variables** → **Actions** →
**New repository secret**, три штуки:

| Имя | Значение |
|---|---|
| `ASC_KEY_ID` | Key ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_P8` | весь текст `.p8`-файла вместе со строками `-----BEGIN PRIVATE KEY-----` и `-----END PRIVATE KEY-----` |

### 3. Переменные облачного окружения (для Claude)

В Claude: меню облачного окружения в заголовке сессии → **Edit** → переменные окружения (или
«Network secrets», если такой раздел есть). Три переменные с теми же именами: `ASC_KEY_ID`,
`ASC_ISSUER_ID`, `ASC_KEY_P8`. Если поле однострочное, вставь текст `.p8` как есть:
`asc.py` сам восстановит переносы строк (можно и base64 всего файла). Новая сессия подхватит
переменные. Сеть: `api.appstoreconnect.apple.com` из облака доступен.

### 4. TestFlight на телефоне

App Store Connect → Tenra → **TestFlight** → **Internal Testing** → группа с тобой, включить
**Automatic Distribution**: новые сборки придут в приложение TestFlight сами.

### 5. App Group для виджетов (основатель, один раз)

Приложение и расширение виджетов (`dakacom.Tenra.TenraWidgets`) делят данные через App Group
`group.dakacom.Tenra` (`WidgetSnapshotStore`, [domains/intents.md](domains/intents.md) §8).
Автоматическая подпись из облака с ключом API создаёт App ID и профили, но группу не
регистрирует и к App ID не привязывает: без этого архив падает с «Authentication failed: Make
sure a bearer token was provided…» и «No profiles for 'dakacom.Tenra' were found» на обеих целях.
В [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list) →
Certificates, Identifiers & Profiles → Identifiers:

1. **«+» → App Groups** → Description `Tenra`, Identifier `group.dakacom.Tenra` → Register.
2. **`dakacom.Tenra`** → Capabilities → отметить **App Groups** → Configure → выбрать
   `group.dakacom.Tenra` → Continue → Save (старые профили станут недействительными, это норма:
   сборка создаст новые).
3. **«+» → App IDs → App** → Description `Tenra Widgets`, Bundle ID Explicit
   `dakacom.Tenra.TenraWidgets` → отметить **App Groups** → Register; затем открыть его,
   App Groups → Configure → `group.dakacom.Tenra` → Save.

После этого Claude запускает TestFlight снова; профили для обеих целей сборка сделает сама.

## Каждая сборка

Порядок выпуска версии целиком (сервер, сборка, тексты, отправка, что проверить после):
[release.md](release.md). Здесь только сама сборка.

Claude запускает TestFlight через GitHub API (или ты: Actions → TestFlight → Run workflow, ветка
`main`). Сборка и загрузка 15-25 минут, обработка в App Store Connect ещё 10-30 минут. Итог запуска
показывает номер сборки, Xcode и таблицу сборок после обработки.

- Номер сборки = номер запуска + 1 (сборка 1 новой версии остаётся для загрузки из Xcode); свой
  номер можно задать в поле `build_number`.
- **Xcode:** с 21.10.2026 все workflow на macOS (TestFlight, CI, DesignKit update, Screenshots, Mockups,
  Onboarding shots) идут на раннере GitHub `xcode-27` (образ Xcode 27 на macOS 27, у GitHub пока в статусе
  preview) с Xcode 27.0. Поэтому сборка из облака содержит интерфейс iOS 27 (код за
  `#if compiler(>=6.4)`) и годится для App Store: Mac для релиза больше не нужен. Итог запуска
  пишет, каким Xcode собрано, и предупреждает, если Xcode старше 27.
- **Версия Xcode закреплена** (`xcode-version: "27.0"`), а не `latest-stable`: в образе рядом
  лежат 27.1 RC и 27.2 beta. Новую версию ставить сразу во все шесть workflow, вместе с Xcode
  на Mac. Раннер `xcode-27-xlarge` быстрее, но его минуты платные даже для публичного репозитория,
  поэтому не используется.
- **Время:** образ `xcode-27` примерно вдвое медленнее `macos-26`: CI около 40 минут (20 сборка,
  20 тесты), поэтому таймаут CI и DesignKit update 90 минут, Screenshots 180. Архив TestFlight
  без тестов укладывается в 60.
- **Когда идёт CI (`ci.yml`):** macOS-раннеров у аккаунта несколько на всех (Tenra, Dalada, Platina
  и DesignKit), поэтому CI собирает только то, что читает сборка: пуш в `main` или `claude/**`,
  который меняет `Tenra/`, `TenraTests/`, `TenraUITests/`, `TenraWidgets/`, `Tenra.xcodeproj`,
  файлы линта в `scripts/` или сам workflow. `appstore/`, `scripts/`, `server/`, `social/` и
  документы CI не запускают. Новый пуш в ту же ветку отменяет незаконченный прогон старого коммита.
  Коммит, запушенный и в ветку, и в `main`, собирается один раз: первый не отменённый прогон
  коммита собирает, следующий пропускает сборку и называет его в итоге (задача «First run of this
  commit»). Ручной запуск собирает всегда.
- **Симуляторы:** в образе рантаймы iOS 27.0 (iPhone 17, 17e, Air, 18 Pro, 18 Pro Max) и с 23.10
  iOS 27.1. CI берёт iPhone с новейшего рантайма по id; Screenshots сам создаёт iPhone 17 Pro
  (устройство кадров стора) на новейшем рантайме, который его принимает: 27.1 отвечает
  «Incompatible device», поэтому рантаймы перебираются от новых к старым.

## Команды `appstore/asc.py`

```bash
python3 appstore/asc.py status                  # версии, последние сборки, встроенные покупки
python3 appstore/asc.py builds [--limit 15]
python3 appstore/asc.py wait-build --build 12 --version 1.5 --wait 40
python3 appstore/asc.py prepare-version --version 1.5 --build 6 [--wait 30]
                                                # создать версию (выпуск после одобрения), What's New
                                                # из docs/release-notes.md, выбрать сборку; без отправки.
                                                # Версия уже в черновике отправки (prepare-review):
                                                # только меняет сборку, тексты не трогает
python3 appstore/asc.py keywords --locale ru,en-US   # слова из поля Keywords: к ним привязываются спец. страницы
python3 appstore/asc.py metadata [--version 1.7] [--descriptions]
                                                # описания целиком (--descriptions); по локалям: название, подзаголовок, Promotional Text,
                                                # длины описания и ключей, основной язык; сами ключи
                                                # только вне Actions (лог публичный)
python3 appstore/asc.py push-metadata [--apply]  # тексты из appstore/metadata.json: название и подзаголовок
                                                # (пока версия готовится), Promotional Text, ключи целиком
                                                # или keywordsAdd/keywordsRemove к тому, что есть, описание
                                                # целиком или descriptionReplace (пары «было, стало»);
                                                # недостающую локаль создаёт по copyFrom (описание, ссылки,
                                                # What's New; кадры и картинки берёт по screenshotsFrom,
                                                # если он есть); пустую локаль версии, которую ASC
                                                # заводит вместе с языком, дополняет так же;
                                                # адрес политики (privacyPolicyUrl, один на все
                                                # языки, пока версия готовится); печатает адреса
                                                # поддержки и маркетинга версии и переводит их со
                                                # старого хоста dkicekeeper.github.io на
                                                # dklapps.github.io. Тесты без сети:
                                                # python3 -I appstore/test_asc.py.
                                                # Без --apply только показывает изменения
python3 appstore/asc.py custom-pages            # специальные страницы и состояние их версий
python3 appstore/asc.py push-custom-pages [--submit]
                                                # создать/обновить страницы из appstore/product-pages.json
python3 appstore/asc.py push-experiment [--submit | --start]
                                                # тест страницы из того же файла; --start после одобрения
python3 appstore/asc.py subscription-prices [--territory KAZ]   # цены подписок в стране, с запланированными
python3 appstore/asc.py push-price --product tenra.pro.annual --price 7990 [--territory KAZ] [--start YYYY-MM-DD] [--apply]
                                                # новая цена (точка цены страны) с даты, не раньше завтра
                                                # (сегодня API не принимает; по умолчанию завтра); текущие
                                                # подписчики платят прежнюю (preserveCurrentPrice)
                                                # разовая покупка (lifetime): сразу, без --start
python3 appstore/asc.py push-iap-multiple [--product tenra.pro.lifetime] [--of tenra.pro.annual] [--times 3] [--apply]
                                                # разовая покупка в каждой витрине = N цен подписки
                                                # там же (ближайшая точка цены), сразу; после этого
                                                # все витрины с ценой вручную, за базовой не идут
python3 appstore/asc.py push-tier [--monthly 4.99] [--annual 24.99] [--lifetime 69.99] [--territory USA,DEU] [--apply]
                                                # три продукта в дорогих витринах (HIGH_TIER в asc.py)
                                                # по местным эквивалентам цен США; подписки через 2 дня,
                                                # lifetime сразу
python3 appstore/asc.py nominations             # заявки на featuring и их состояние
python3 appstore/asc.py push-nomination [--submit]
                                                # заявка из appstore/nomination.json черновиком в ASC
                                                # (Featuring → Nominations); --submit отправляет Apple,
                                                # а уже отправленную обновляет (кроме типа и приложения)
python3 appstore/asc.py app-events              # события в App Store: состояние, даты, языки
python3 appstore/asc.py push-app-event [--event NAME] [--apply] [--submit]
                                                # события из appstore/app-events.json (или одно, в
                                                # названии которого есть NAME): событие, расписание,
                                                # тексты на всех языках файла, карточка и страница
                                                # события; без --apply только показывает; --submit
                                                # отправляет на проверку (по слову основателя)
python3 appstore/asc.py retention-messages      # удерживающие сообщения Apple: версии, их статус,
                                                # языки и подписки, к которым привязаны
python3 appstore/asc.py push-retention-message [--apply]
                                                # сообщение из appstore/retention-message.json (Apple
                                                # показывает его, когда человек начинает отменять
                                                # подписку): версия с текстом на всех языках файла,
                                                # привязка к подпискам файла, картинка из поля
                                                # image, если оно есть (3840x2160, одна на все
                                                # языки, RETENTION_MESSAGE_ASSET); без --apply только
                                                # показывает; на проверку не отправляет, это делает
                                                # prepare-review вместе с версией приложения
python3 appstore/asc.py iap-prices [--product tenra.pro.lifetime] [--territory KAZ,USA]
                                                # разовая покупка: базовая страна, цены, заданные
                                                # вручную, и цена витрин, которые идут за базовой
python3 appstore/asc.py release-date --version 1.7 [--on 2027-01-05T09:00+05:00 | --at-once | --manual] [--apply]
                                                # когда одобренная версия выйдет: не раньше часа, сразу
                                                # или по кнопке; без --apply только показывает
python3 appstore/asc.py review-notes --version 1.7 [--apply]   # заметки для App Review из release-notes.md
python3 appstore/asc.py prepare-review --version 1.7 [--build N] [--submit]
                                                # черновик отправки на проверку: версия, спецстраницы
                                                # и удерживающее сообщение в подготовке;
                                                # без --submit не отправляет, отправляет основатель
                                                # кнопкой в ASC. --submit отправляет (только когда
                                                # основатель так сказал); --build N: ничего не делает,
                                                # если у версии другая сборка. В Actions поле build,
                                                # --submit в args.
                                                # Спецстраницу с кадрами в обработке ASC не берёт
                                                # (ASSET_IN_POST_PROCESSING): повторить через пару минут
python3 appstore/asc.py reviews [--limit 20]    # отзывы с текстом (оценки без текста API не отдаёт)
python3 appstore/asc.py availability            # в скольких странах доступно, статус DSA в ЕС
python3 appstore/asc.py crashes [--build 12]    # отчёты о сбоях из TestFlight, без данных тестировщика
python3 appstore/asc.py sales [--days 7]        # продажи и выручка по дням; в Actions только с seal_to
```

**Цены: правила** ([promotion-plan.md](promotion-plan.md) §2 «Цены по витринам», там же таблица
текущих цен). Перед любым утверждением о цене и перед любой сменой: прочитать её здесь
(`subscription-prices`, `iap-prices`). Смена всегда в два шага: прогон без `--apply`, его таблица
основателю, после согласия `--apply`. У подписки цена меняется в одной стране; у lifetime базовая
страна KZ, и смена там меняет цену во всех витринах сразу.

Нужны `pyjwt` и `cryptography` (в облачном контейнере уже есть; в Actions ставятся в venv).
Vendor number для отчётов о продажах — 94171379 (`ASC_VENDOR_NUMBER`, если изменится).

## Ссылки кампаний

Ссылка, по которой App Store Connect отдельно считает установки из одного места (Аналитика →
Приобретение → Кампании; данные видны, когда по ссылке поставили приложение минимум 5 человек):
`https://apps.apple.com/app/apple-store/id6761530361?pt=128728453&ct=<кампания>&mt=8`. Код
провайдера `pt=128728453` один на весь аккаунт разработчика и не секрет (он виден в любой такой
ссылке); API App Store Connect его не отдаёт, поэтому он записан здесь. Новую кампанию можно не
создавать в интерфейсе: достаточно своего `ct` (до 30 знаков, как в поле формы). Уже есть: `threads`
([threads.md](threads.md)).

## События в App Store

Событие (In-App Event) показывается в поиске App Store, на странице приложения и во вкладке
«Сегодня»: карточка с картинкой, значком (`CHALLENGE`, `SPECIAL_EVENT` и др.), названием и коротким
описанием. Новой версии приложения не нужно, проверка у Apple отдельная (около суток).

- **Файл:** `appstore/app-events.json`, по событию на запись: `referenceName` (по нему команда
  находит событие в App Store Connect), `badge`, `purpose`, `priority`, `purchaseRequirement`,
  `schedule` (время в UTC; Алматы UTC+5; `territories`: `available`, то есть все витрины, где
  продаётся приложение), `deepLink`, `art` и тексты на 14 языках (en-GB с русскими текстами, D9).
- **Deep link обязателен:** без него App Store Connect не берёт событие на проверку (HTTP 409,
  `deepLink` required). Ссылка своей схемы `tenra://`, её разбирает `AppCoordinator.handleDeepLink`
  ([domains/intents.md](domains/intents.md)): челлендж записей ведёт в `tenra://add` (помощник
  или форма записи), итоги года в `tenra://year-review` (экран итогов с 1.10; версия без этой
  ссылки просто открывает приложение). Новое событие с новой ссылкой: сначала её разбор в
  приложении, в версии, которая выйдет до начала события.
- **Правила Apple, их проверяет команда до записи:** название до 30 знаков, короткое описание до
  50, длинное до 120; событие идёт не дольше 31 дня и показывается не раньше чем за 14 дней до
  начала; без длинных тире.
- **Картинки:** `python3 scripts/compose_event_art.py` рисует в `screenshots/art/events/<событие>/`
  карточку 3840×2160 (16:9) и страницу события 2160×3840 (9:16) из фона и Тэна картинок магазина,
  без слов: название и описание App Store кладёт поверх нижней части сам, на языке зрителя. PNG без
  прозрачности. Команда загружает их в библиотеку ассетов и ставит на каждый язык события
  (`EVENT_CARD_ASSET`, `EVENT_DETAILS_PAGE_ASSET`).
- **Порядок:** `push-app-event` (пробный прогон), `--apply` (черновик в App Store Connect, людям не
  виден), тексты основателю, после его согласия `--submit`. Событие на проверке, одобренное или
  опубликованное команда не трогает. В Actions: команда `push-app-event`, поле `args`
  (`--event year --apply`; название одним словом: `args` делится по пробелам).

## Скриншоты, специальные страницы и тест страницы

1. **Снять экраны:** Actions → Screenshots (`frames`: `all` снимает 01-21, `cpp` только 02 и
   09-12 для специальных страниц, `ten` только кадры Тэна 07, 13, 14, 17-19, `autocapture` только
   кадры автозаписи 20-21, `analytics` только Аналитику 03-05 и автозапись 20-21, `home` только главную 01). Workflow держит один запуск и одну
   очередь: новый запуск, пока один ждёт, отменяет ждущий. Шаг Тэна или автозаписи, который ничего не нашёл,
   кладёт рядом `90-debug-<шаг>` (экран) и `90-debug-<шаг>-tree` (дерево доступности, текст); деревья печатаются и в лог шага Debug trees. Артефакт `raw-screenshots` кладётся в `screenshots/raw/<локаль>/`. Облачная сессия артефакт скачать не может: ей запускать с ветки (не `main`) и `commit: true`, тогда кадры (без `90-debug`) коммитятся в `screenshots/raw/<локаль>/` этой же ветки. Пока Тэн пишет на главной, его карточка сдвигает готовые вопросы под строку ввода: тест сначала прокручивает вопрос над ней, а назад к главной идёт только системной кнопкой Back (первая кнопка тулбара главной открывает список чатов).
   На образе `xcode-27` семь локалей со всеми кадрами снимаются 70-100 минут, поэтому 14 наборов
   (13 локалей и `kk`, о нём ниже) идут двумя запусками по семь; `home` по всем 14 около 25 минут. Перед сборкой просмотреть кадры:
   у первой локали запуска логотипы подписок могут не успеть загрузиться (квадраты с буквами
   вместо Netflix и YouTube), сумма или строка истории может попасть в кадр посреди анимации.
   Такие локали переснять отдельным запуском, первой поставив другую. Бывает и хуже: первая
   локаль приходит без части данных демо (без подписок, бюджетов и сообщения Тэна на главной,
   19.10 так вышло у de-DE), её переснять так же. 25.12 первая локаль дважды упала на «Insights did not load» (снято 2 кадра из 21): первой ставить ту, что уже снята. У tr таб-бар на 05 свёрнут,
   а заголовок долгов (16) мелкий: длинные строки прокручивают экран, это норма.
   В режиме ScreenshotDemo Тэн доступен и в симуляторе: ответы играет
   `ScreenshotDemoTransport` без сети, а сид добавляет цели, долги и подписку со списанием
   завтра (сообщение Тэна на главной). Кадры 13-16: ответ Тэна на карточках, черновик из
   голоса, цель, долги; 07 теперь голосовой экран Тэна. Кадры 17-19 для специальных страниц:
   ответы Тэна про подписки, деньги во всех валютах и досрочный платёж по кредиту. В демо у Тэна
   четыре готовых вопроса (этот месяц, подписки, валюты, кредит), тест нажимает их по порядку,
   и на каждый `ScreenshotDemoTransport` вызывает свой инструмент; слова ответов и вопросы без
   своего пресета лежат в `ScreenshotDemoTenLines`. Кадры 20-21, автозапись: «На проверку»
   (Настройки › Автозапись оплат › Проверить оплаты: оплаты Apple Pay, которые записались сами, с логотипами мерчантов и
   категорией, выбранной Tenra) и экран мерчанта (там же › Категории продавцов › Starbucks).
   Сид кладёт эти оплаты в `WalletCaptureStore` так же, как `LogWalletPaymentIntent`, с памятью
   мерчанта и карты и логотипами в `MerchantLogoStore` (`ScreenshotDemoSeeder.buildApplePay`) и
   сбрасывает всё это на каждом запуске; тест снимает их последними, после Тэна. Строки Истории
   оплату из Wallet никак не отмечают, поэтому кадр автозаписи снят с «На проверку», а не с Истории.
   «На сегодня» (кадр Аналитики) считается по карте и наличным: накопления в долларах в демо вне
   общего баланса, а лишнее с карты после последней зарплаты уходит на депозит одним переводом
   (`ScreenshotDemoSeeder.buildSavingsTransfer`, по балансу из `BalanceCalculationEngine`),
   поэтому в день до зарплаты (5-е число, `ScreenshotDemoDataset.payday`) выходит около 38 EUR в валюте локали, в какой бы день ни снимали.
   Квартира (`ScreenshotDemoSeeder.buildApartment`, слова на языках в `ScreenshotDemoAssetLines`):
   куплена пять лет назад, оценена от руки и по объявлениям (сайт рынка локали: krisha.kz, idealista,
   suumo…), сдаётся год, аренда в своей категории доходов; она на карточке «Активы» в Финансах и в
   капитале Аналитики, а аренда за год уходит тем же переводом на депозит. Платёж по кредиту
   записан до копейки, поэтому месяц кредита «Оплачено» (кадр 12), и уплаченные проценты
   посчитаны; это держит `ScreenshotDemoDatasetTests`.

   **kk (казахский)** не язык App Store Connect: казахского там нет. Его кадры снимаются и
   собираются только для en-GB (решение D9: тексты en-GB русские, кадры и картинки iOS 27
   казахские). Съёмка: `kk|kk|kk_KZ|KZT` в `capture_screenshots.sh`, демо-данные и слова Тэна на
   казахском (`case "kk"` в `ScreenshotDemoLexicon` и `ScreenshotDemoTenLines`), категории из
   `kk.lproj`, марки (Starbucks, Netflix, Magnum) как есть. Голосовая фраза демо «Таксиге 2500
   теңге жұмсадым» называет «такси»: казахских ключей в голосовом парсере пока нет, а это слово он
   знает из русского, поэтому черновик 14 собирается на телефоне в «Көлік» (тест
   `kazakhDemoPhraseIsDraftedOnThePhone`).
2. **Собрать кадры:** `python3 scripts/compose_screenshots.py [локали] [--frames 13-ten-answer …]`
   кладёт 1320×2868 в `screenshots/final/<локаль>/`. Фон и iPhone берутся из шести шаблонов
   `screenshots/templates/background-a…f.png` (сняты с макетов Figma, файл Tenra, страница
   «Screenshots L10n»), экран вставляется в дисплей модели с Dynamic Island поверх, подпись из
   `scripts/screenshot_captions.json`: заголовок Inter SemiBold 98, подзаголовок Inter Medium 58
   (ja и ko: Noto Sans JP/KR; казахские ә ғ қ ң ө ұ ү һ і есть в самом Inter), не больше двух
   строк каждый, строки выровнены по длине; `\n` в подписи ставит перенос руками. Какой кадр на
   каком фоне: `FRAMES` в скрипте (в порядке
   магазина один фон не стоит два раза подряд). Нужны Pillow и numpy; шрифты скрипт берёт из
   системы или скачивает в `~/.cache/tenra-fonts`. Новый дизайн фона или модели: экспортировать
   шаблон из Figma без подписи, экран залить чёрным, положить в `screenshots/templates/`.
3. **Отправить:** скриншоты версии: `push-version-screenshots` с `version` (кадры из
   `defaultOrder` в `scripts/screenshot_captions.json`, у tr свой `order`, не больше 10; с 1.7
   первым идёт кадр автозаписи 20);
   специальные страницы: `push-custom-pages --submit` (пятая, «Автозапись», с кадрами 20, 21, 09 и
   01; если 20-21 собраны не во всех локалях, команда останавливается на «Missing screenshots» для
   всех страниц, как и `push-version-screenshots`); тест страницы: `push-experiment --submit`,
   потом после одобрения `push-experiment --start`. Повторный запуск не перезаливает
   неизменённые скриншоты.
   en-GB берёт кадры из `screenshots/final/kk/`: `screenshotsFrom: kk` в `appstore/metadata.json`
   важнее `copyFrom: ru` (тот даёт тексты), папку выбирает `screenshot_source` в `asc.py`.
   `push-version-screenshots` и `push-creatives` идут по локализациям версии и доходят до kk
   только через en-GB, `push-experiment` папку kk пропускает (`screenshots_only`). Если kk не
   собран, `push-version-screenshots` останавливается на en-GB («Missing screenshots»: остальные
   локали отправить через `--locale`). На специальных страницах en-GB с текстами ru, ключами из
   своего поля и кадрами kk: `push-custom-pages` добавляет его, когда страница уже есть, а отказ
   App Store Connect (en-GB в приложении есть с 1.7) пишет строкой в таблицу и идёт дальше;
   без кадров kk команда тоже останавливается на «Missing screenshots».
4. **Шапка и кадр для поиска (iOS 27):** `python3 scripts/compose_store_art.py [локали]
   [--preview <папка>]` собирает в `screenshots/art/<локаль>/` шапку `header.png` (3840×1646:
   Тэн и фраза `header` из `scripts/screenshot_captions.json`) и кадр поиска `search.png`
   (3840×2560: заголовок и один экран в iPhone, ответ Тэна 13), для каждой специальной
   страницы `search-<страница>.png` по её `searchFrame` в `product-pages.json`. Тэн берётся из
   `screenshots/art/ten/` (Actions → Screenshots с `art`: тест `StoreArtRenderTests` рисует его
   через `ParticleCreature.image`). Всё важное держать в безопасных зонах Apple (`SAFE` в
   скрипте): на iPhone видна только середина шапки, а поиск показывает кадр шириной около
   365 pt, `--preview` кладёт копию в 384 px, по ней проверять, что заголовок читается.
   en-GB берёт картинки из `screenshots/art/kk/` (тот же `screenshotsFrom`); у kk фраза шапки
   длиннее и ложится в три строки.
   Отправка: `push-creatives` (по умолчанию на вышедшую версию, новая версия не нужна),
   `--pages` ставит их и на специальные страницы (после `push-custom-pages` без `--submit`),
   `--submit` отправляет новые картинки и версии страниц на проверку. Вышедшая версия берёт только
   одобренную картинку: такие строки помечены «after review», и после одобрения картинок команду
   запустить ещё раз без `--submit`, она поставит их на версию. Специальные страницы в подготовке
   берут картинки сразу и уходят на проверку вместе с ними. Версия страницы в черновике отправки
   (`prepare-review`) хранит свои картинки, новых не берёт («not placed»): картинки ставить до
   `prepare-review`. Что на самом деле ушло на проверку и в
   каком состоянии, показывает `review-submissions` (отправки, их элементы, картинки библиотеки). Картинка загружается в
   библиотеку один раз: в её `referenceName` md5 файла; размещение с другой картинкой
   заменяется (изменить размещение API не даёт). Картинка, которая уже стоит на
   версии или странице из этой отправки, уходит вместе с ними: отдельным элементом Apple её не берёт
   (409 `BLOCKED_BY_EMBEDDED_REVIEW`), и это не ошибка. Список библиотеки не показывает картинки, которых App Review
   ещё не видел: их `push-creatives` берёт из размещений. Стоит ли на версии та же картинка, что в
   репозитории, показывает `store-pages` с `version`.
5. **Возрастной рейтинг:** `age-rating` показывает ответы анкеты против ответов Tenra в
   `asc.py`, `age-rating` с `args` `--apply` ставит их на версию в подготовке. Анкету App
   Privacy API не умеет: только веб-форма.

Ключевые слова специальной страницы берутся только из поля Keywords этой локали (`keywords`),
одно слово принадлежит одной странице. Тест страницы идёт на версии, которая сейчас в магазине,
один за раз, до 90 дней; иконку в нём не проверить, пока альтернативных иконок нет в сборке.

## Apple Ads API

`appstore/ads.py` читает кампании Apple Ads и добавляет ключи и минус-слова через
[Apple Ads Platform API](https://developer.apple.com/documentation/apple-ads-platform-api)
(`api.ads.apple.com/v1`). Старый Campaign Management API v5 Apple отключает 26.01.2027, поэтому
скрипт сразу на новом; вход (OAuth) и ключи у них общие.

### Один раз: API-пользователь и ключ (основатель)

Шаги по документации Apple: [OAuth для Platform API](https://developer.apple.com/documentation/apple-ads-platform-api/implementing-oauth-for-the-apple-ads-platform-api)
и [справка Apple Ads](https://ads.apple.com/app-store/help/campaigns/0022-use-the-apple-ads-platform-api).

1. **Пригласить API-пользователя.** [ads.apple.com](https://ads.apple.com) → войти администратором
   (Account Admin) → имя справа вверху → **Account Settings** → **User Management** →
   **Invite Users**: имя, фамилия, Apple Account (почта) и роль:
   - **API Account Read Only**: только чтение (`campaigns`, `report`, `search-terms`, `keywords`,
     `negatives` без `--apply`);
   - **API Account Manager** или **API Campaign Manager**: ещё и запись (`negatives`,
     `add-keywords`, `set-bid`, `pause`, `set-budget`, `new-campaign`, `new-adgroup` с `--apply`).
     Для еженедельной гигиены нужна она. С 14.12.2026 ключ у API-пользователя общий с
     Warehouse, а секреты `ADS_*` лежат в секретах организации DKLapps (Tenra и Warehouse):
     у API-пользователя один открытый ключ, новый ключ ломал старые секреты. Секрет
     репозитория с тем же именем перекрыл бы секрет организации, поэтому в репозиториях их нет.

   Удобнее отдельный Apple Account (вторая почта), чтобы у основного осталась роль Account Admin.
   Приглашение приходит письмом с кодом: открыть ссылку из письма, войти этим Apple Account (из
   основного перед этим выйти) и ввести код.
2. **Пара ключей** (Терминал на Mac, в любой папке):
   ```bash
   openssl ecparam -genkey -name prime256v1 -noout -out private-key.pem
   openssl ec -in private-key.pem -pubout -out public-key.pem
   ```
   `private-key.pem` никому не показывать и в репозиторий не класть. Если он утёк: новая пара,
   новый публичный ключ в Apple Ads и новые секреты.
3. **Публичный ключ в Apple Ads.** Войти API-пользователем → **Account Settings** → **API** →
   вставить весь текст `public-key.pem` (со строками BEGIN и END) в поле **Public Key** → **Save**.
   Над полем появятся `clientId`, `teamId` и `keyId`. Поменять ключ потом: там же, **Edit**.
4. **Секреты в GitHub, на уровне организации:** github.com/organizations/DKLapps/settings/secrets/actions →
   **New organization secret**, доступ Selected repositories (Tenra, Warehouse):

   | Имя | Значение |
   |---|---|
   | `ADS_CLIENT_ID` | `clientId` (`SEARCHADS.…`) |
   | `ADS_TEAM_ID` | `teamId` (`SEARCHADS.…`) |
   | `ADS_KEY_ID` | `keyId` |
   | `ADS_PRIVATE_KEY` | весь текст `private-key.pem` со строками `-----BEGIN EC PRIVATE KEY-----` и `-----END EC PRIVATE KEY-----` |
   | `ADS_ACCOUNT_ID` | необязательно: id рекламного аккаунта, если API-пользователю доступно несколько. Без него скрипт берёт первый, где читаются кампании (аккаунт Apple Ads Basic API не обслуживает, 403), и печатает список; разово аккаунт задаёт поле `account` запуска (`--account`). Кампании Tenra в аккаунте **Daulet Kydrali (22970790)**, он стоит в `account` по умолчанию (решение основателя 10.11); второй аккаунт API-пользователя, Search Ads Basic (22939152), API не обслуживает |

   Для облачной сессии Claude те же переменные в окружении, как `ASC_*` в шаге 3 выше; ключ из
   однострочного поля скрипт соберёт сам (можно и base64 всего файла). `appleid.apple.com` и
   `api.ads.apple.com` из облака доступны (09.11).

Проверка: Actions → Apple Ads → `campaigns`. Первая строка итога: рекламный аккаунт и роль
API-пользователя.

### Команды `appstore/ads.py`

```bash
python3 appstore/ads.py campaigns               # кампании: статус, страны, место, стратегия, дневной бюджет; группы
python3 appstore/ads.py report [--days 7] [--campaign KZ-Category]
                                                # по кампаниям и группам: показы, тапы, TTR, установки
                                                # (по тапу и по просмотру), конверсия тап → установка;
                                                # траты, средняя цена тапа, CPI
python3 appstore/ads.py daily [--days 30] [--campaign KZ-Category]
                                                # по дням: показы, тапы, установки всего и по кампаниям,
                                                # доля дневных бюджетов, потраченная за день (около 100%:
                                                # день упёрся в бюджет, не в ставки); от 2 до 90 дней
python3 appstore/ads.py search-terms --campaign KZ-Discovery [--adgroup "Search Match"] [--days 7]
                                                # поисковые запросы, больше тапов выше; помечает тапы без
                                                # установок; в конце кандидаты в минус-слова и в точные ключи
python3 appstore/ads.py keywords --campaign KZ-Category [--adgroup Общие] [--days 7]
                                                # ключи: соответствие, статус, ставка, показы, тапы,
                                                # установки; помечает 100+ тапов без установок
python3 appstore/ads.py negatives --campaign KZ-Discovery [--add "слово, ещё слово"] [--match EXACT] [--apply]
                                                # минус-слова кампании и её групп; --add показывает, что
                                                # добавит (в кампанию, с --adgroup в группу), --apply добавляет
python3 appstore/ads.py add-keywords --campaign KZ-Category --adgroup Общие --add "учет денег" [--bid 0.40] [--apply]
                                                # ключи в группу, так же: без --apply только показывает
python3 appstore/ads.py set-bid --campaign US-Test --adgroup Long-tail --add "budget app" --bid 3.50 [--apply]
                                                # ставка ключей, которые уже есть в группе, так же: без --apply только показывает
python3 appstore/ads.py pause [--campaign KZ-Brand] [--resume] [--apply]
                                                # пауза кампании, без --campaign всех; --resume включает обратно
python3 appstore/ads.py set-budget --campaign KZ-Category --budget 1.00 [--apply]
                                                # дневной бюджет кампании, так же: без --apply только показывает
python3 appstore/ads.py new-campaign --campaign KZ-Competitor --name US-Test --country US --budget 5.00 [--paused] [--apply]
                                                # новая кампания как KZ-Competitor (приложение, место, стратегия),
                                                # со своим именем, странами и бюджетом; ключей и групп нет
python3 appstore/ads.py new-adgroup --campaign US-Test --name Long-tail --bid 1.50 [--like "KZ-Competitor/Competitors"] [--apply]
                                                # группа со своей ставкой, без поискового соответствия;
                                                # --like берёт таргетинг (устройства, аудиторию) другой группы;
                                                # ключи потом add-keywords
python3 appstore/ads.py ads [--campaign US-Test]  # объявления групп: статус, показывается ли, страница;
                                                # группа без своего объявления показывает основную страницу
python3 appstore/ads.py eligibility [--country US] # где Apple разрешает рекламировать приложение
python3 appstore/ads.py popularity --country US [--genre FINANCE] [--add "budget app, expense tracker"]
                                                # популярность запросов за прошлую неделю (1-100) и ваших ключей
python3 appstore/ads.py new-ad --campaign US-Test --adgroup Long-tail [--like "KZ-Category/Подписки"] [--apply]
                                                # объявление группы: основная страница или страница
                                                # объявления другой группы (спецстраница)
python3 -I appstore/test_ads.py                 # тесты без сети: подпись, запросы, разбор ответов
```

Кампания и группа: id, имя или часть имени (`discovery`). Дни заканчиваются вчера, по часовому
поясу рекламного аккаунта. `--match` по умолчанию `EXACT` (в плане все минус-слова точные); слово,
которое уже есть с тем же соответствием, второй раз не добавляется. Ставка `--bid` в валюте
аккаунта, без неё ключ берёт ставку группы. После `add-keywords` с точным ключом скрипт печатает
команду, которая добавит то же слово минус-словом в KZ-Discovery (только для кампаний в KZ; правило §5 B
[promotion-plan.md](promotion-plan.md)). Паузу ключа скрипт не ставит: она в веб-интерфейсе.

В Actions поля `command`, `campaign`, `adgroup` и `days`, остальное в `args`, например
`--add "учет расходов, бюджет" --apply` (кавычки как в терминале).

**Деньги в публичном логе.** В Actions скрипт не печатает траты, цену тапа, CPI, ставки и бюджеты
(в таблице `hidden`). Токен, client secret и ключ не печатаются нигде. Деньги Claude смотрит
зашифрованным запуском (`seal_to`, выше) или из облачной сессии с ключами в окружении.

**Каждую субботу, пока реклама идёт** (с 18.12.2026 она на паузе; §7 [promotion-plan.md](promotion-plan.md)): `search-terms --campaign
KZ-Discovery`; удачные запросы `add-keywords --campaign KZ-Category --adgroup Общие --add "…"
--apply` (и минус-словом в Discovery), мусор `negatives --campaign KZ-Discovery --add "…"
--apply`; `keywords` по кампаниям (100+ тапов без установок: на паузу); `report` для CPI и
тапов, установка → пробный по RevenueCat.

## Макеты экранов

Как выглядит экран до того, как он попадёт в сборку, без Mac: Actions → **Mockups**
(`mockups.yml`) → Run workflow, ветка с правкой. Из облачной сессии:

```bash
gh api -X POST repos/DKLapps/Tenra/actions/workflows/mockups.yml/dispatches \
  -f ref=<ветка> -f 'inputs[languages]=ru en' -f 'inputs[only]=firstEntry entryForms'
```

`only` рисует только названные тесты набора; пустой рисует все.

Сам он не запускается (решение владельца 2026-12-22): рендер занимает общий Mac примерно на 40
минут. Поэтому **кто меняет вид экрана, запускает макеты сам**, один раз, когда правка готова, и
смотрит картинки до мержа; без них такую правку в `main` не вливают. Новый запуск на той же ветке
отменяет незаконченный. Вход `only` (`-f 'inputs[only]=analytics analyticsChart'`) рисует только названные
тесты набора. Набор `ScreenMockupTests` рисует экраны в окне
симулятора (`drawHierarchy`: стекло, панели и прокрутка выходят как на телефоне) на каждом языке
из входа `languages` (по умолчанию `ru en`), в светлой и тёмной теме, и кладёт PNG в артефакт
`mockups` (`<язык>/<экран>-light.png`). Те же картинки кладутся в ветку `mockups/<ветка>` (перезаписывается при каждом рендере): облачная сессия не может скачать артефакт, но читает файлы ветки через API (`gh api -H 'Accept: application/vnd.github.raw' 'repos/DKLapps/Tenra/contents/ru/<экран>-light.png?ref=mockups/<ветка>'`). В обычном CI набор пропускается: он включается
переменной `MOCKUP_DIR`. Макет экрана живёт в наборе, пока его вид на утверждении, потом удаляется.

Онбординг целиком, на настоящем приложении: Actions → **Onboarding shots** (`onboarding-shots.yml`,
тоже только вручную, так же через `dispatches`). Ставит приложение начисто на симулятор, проходит приветствие, валюту, счёт, категории и
Главную с карточкой Тэна, записывает по ней первую трату (без RevenueCat) и кладёт PNG в артефакт `onboarding-shots` и в ветку
`onboarding-shots/<ветка>` (`<язык>/01-welcome.png` … `08-home-after.png`). Вне workflow тест пропускается:
он включается переменной `SHOT_DIR`.

## Если что-то пошло не так

- **«Add the ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 repository secrets»** — нет секретов
  (шаг 2), имена с учётом регистра.
- **«Add the ADS_CLIENT_ID, ADS_TEAM_ID, ADS_KEY_ID and ADS_PRIVATE_KEY repository secrets»** или
  «No Apple Ads API credentials»: нет секретов Apple Ads ([Apple Ads API](#apple-ads-api), шаг 4).
- **«Apple refused the API credentials (HTTP 400: invalid_client)»**: `clientId`, `teamId` или
  `keyId` не те, или публичный ключ в Apple Ads не от этого `private-key.pem`.
- **«Apple Ads API: HTTP 403»**: роль API-пользователя не позволяет; для `--apply` нужна
  API Account Manager.
- **«The data couldn’t be read because it isn’t in the correct format»**: сбой подписи Apple, код
  ни при чём. Бывает на шаге загрузки (`exportArchive …` при `ARCHIVE SUCCEEDED` выше) и на
  архиве, где за ним идёт «No profiles for 'dakacom.Tenra' were found»: профили не пришли из
  того же сервиса. Повторить упавшее задание (Re-run failed jobs, тот же номер сборки); 03.11.2026
  так прошли сборки 69 и 71.
- **«Your account has reached the maximum number of certificates»** на архиве (за ним «No
  profiles for 'dakacom.Tenra' were found»): каждая сборка на свежем раннере создаёт сертификат
  разработки через ключ API, а аккаунт держит их ограниченное число (13.11.2026 упёрлись после
  шести сборок за день). Посмотреть: Actions → App Store Connect → `certificates`. Отозвать
  те, что создал раннер («Created via API»): `certificates` с `args`
  `--revoke-development --apply` (без `--apply` только список; личные сертификаты разработки и
  сертификаты распространения не трогает). Потом повторить сборку. Workflow TestFlight делает
  это сам после загрузки.
- **«HTTP 401»** — неверный Key ID, Issuer ID или текст ключа, либо ключ отозван.
- **«HTTP 403»** — у ключа нет нужной роли (продажам нужна Sales, Finance или Admin).
- **Ошибка подписи / «Cloud signing permission error»** при сборке — у ключа в секретах роль ниже
  Admin.
- **«Authentication failed: Make sure a bearer token was provided…»** и «No profiles for …» на
  архиве: у App ID нет App Group, которую просят entitlements (шаг 5).

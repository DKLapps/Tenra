# Releasing Tenra

How a version gets from `main` to the App Store: the same steps every time. What is particular to
the version being prepared (What's New, phone checks, App Review notes, what of it needs the server)
is in [release-notes.md](release-notes.md); the commands, keys and failures of App Store Connect are
in [asc.md](asc.md). Which version is where: [promotion-plan.md](promotion-plan.md) §1 «Релизы».

## Steps

| # | Step | Who |
|---|---|---|
| 1 | Version number | Claude |
| 2 | Server deploy | Claude |
| 3 | TestFlight build | Claude |
| 4 | Phone checks | the owner |
| 5 | What's New, App Review notes | Claude |
| 6 | Store page, site, privacy, paywall | Claude; the App Privacy form is the owner's |
| 7 | `prepare-version` | Claude |
| 8 | The yes for this version and build | the owner |
| 9 | Submission | Claude, after 8 |
| 10 | After the release | Claude |

1. **Version number** (REL-2). `MARKETING_VERSION` in `Tenra.xcodeproj/project.pbxproj`, the same in
   all its places (`grep -c MARKETING_VERSION`: 8, the app, the widgets and the tests). Raise it as soon as the
   version before it is approved: App Store Connect then closes that version's train and rejects
   further uploads under its number. The build number is the workflow's.
2. **The server goes before the app.** Ten's server (`server/assistant`, a Cloudflare Worker) also
   takes the app's usage counts and refuses a whole batch that holds one value it does not know. So when
   the version brings a new tool or reply block, a new `UsageEvents` value or paywall source, or any
   other change of the protocol:
   - merge the server's change first, or in the same PR; its tests run in `assistant.yml` on every push
     to `server/assistant/**`;
   - a changed prompt has a new `PROMPT_VERSION` and a run of the eval
     ([domains/assistant.md](domains/assistant.md) §12);
   - deploy: Actions → **Assistant server** → `deploy`, branch `main`, **before the build reaches
     TestFlight**. Merging does not deploy;
   - check that nothing is left behind: `git log <commit of the last deploy>..origin/main --
     server/assistant` is empty, the deploy job is green and `GET /v1/health` answers
     with the new prompt version, if it changed. Write the date and the commit of the deploy in release-notes.md.

   The server keeps working for the versions already installed: what it drops, they must not need.
3. **TestFlight build** (REL-1, REL-7). From a green `main` (the last CI run that built the
   app's files): Actions → **TestFlight**,
   branch `main`; no question to the owner. The run's summary gives the build number, the Xcode and
   the processed build ([asc.md](asc.md) «Каждая сборка»). "No runner" or a signing hiccup: run it again. Note
   the build in release-notes.md and in promotion-plan.md §1.
4. **Phone checks.** The owner goes through the list of release-notes.md on that very build. A fix
   after that means a new build and a recheck of what it touched.
5. **Texts** (REL-3), in [release-notes.md](release-notes.md):
   - What's New in 14 blocks under `## <locale>` headings (en-US, ru, en-GB with ru's text, de-DE,
     es-ES, es-MX, fr-FR, fr-CA, tr, pt-BR, it, uk, ja, ko), up to 4000 characters each, no em dashes,
     only what a person will see and what is in the build;
   - the App Review notes, in English, as a fenced block after the words **App Review notes** (the
     script looks for exactly that): what is new and how to try it, how to see Pro, what is counted.
     Start from the previous version's ([archive/](archive/), `release-notes-<version>.md`).
6. **What has to match the version** (only what changed):
   - screenshots and custom pages when the screens on them look different ([asc.md](asc.md)
     «Скриншоты, специальные страницы и тест страницы»), Promotional Text, keywords, descriptions and the policy's address through `push-metadata`;
   - the site's support page and privacy policy (`docs/public/`, all languages) and
     `Tenra/PrivacyInfo.xcprivacy` when the app sends or keeps something new; the same change goes
     into the App Privacy form in App Store Connect, by hand, by the owner (the API does not write it).
     Changed the privacy policy or the terms: move their "Last updated" date in the same commit;
   - the paywall, in all eighteen copies, when what Pro includes changes ([promotion-plan.md](promotion-plan.md) §2).
7. **`prepare-version`**: Actions → **App Store Connect** → `prepare-version` with `version` and `build`.
   It creates the version (released by itself after approval), pastes What's New and selects the
   build; it submits nothing. Then `review-notes` with the version and `--apply`. Images, custom pages and
   the retention message, if any, go before the draft submission: a draft takes no new images.
8. **The owner's yes** (REL-8). Ask for this version and this build, and say what was checked on
   the phone and what was not. An earlier yes, or a yes to another build, does not count.
9. **Submission**: `prepare-review` with the version, the build and `--submit`. With `build` given it
   stops if the version carries another build. It sends the version, the custom pages in
   preparation and the retention message as one submission. App Review has taken from a few hours to
   three days; `status` and `review-submissions` show the state.
   With a manual release (`release-date --manual`) an approved version waits for a hand: the owner names
   the day, then the release button in App Store Connect or `release-date --on`. Watch that it does not
   stay approved and unreleased.
10. **After the release** (the state is `READY_FOR_DISTRIBUTION`):
    - move `release-notes.md` to `archive/release-notes-<version>.md` and start it for the next version;
      its row in promotion-plan.md §1 says "in the store" with the build and the date; plans and backlog
      tasks that waited for the version are updated;
    - raise `MARKETING_VERSION` (step 1);
    - Ten's guide (`server/assistant/src/prompt.ts`) describes the version in the store: a new feature
      gets its paragraph now, with a new `PROMPT_VERSION`, the eval and a deploy;
    - the next day: `crashes --build <n>` and PostHog's errors for the new version, `reviews`;
      a week later `app-stats` (first entry, return, paywall, trials) and the week's row in
      promotion-plan.md §6.

## What only the owner does

- The checks on the phone, and the yes to submit.
- The App Privacy form, agreements, tax and bank details in App Store Connect, the review contact.
- Secrets, paid plans, prices (a dry run is shown first).
- A manual release date, if one is wanted: `prepare-version` makes versions that release themselves
  after approval; before the submission `release-date --on … --apply` holds one until an hour and
  `--manual --apply` until someone releases it in App Store Connect.

## Traps

- **A merged server change is not a deployed one.** The deploy is a separate run (step 2).
- **The version already sits in a draft submission** (`READY_FOR_REVIEW`): `prepare-version` changes only
  the build and leaves the texts.
- **"No App Review notes block in release-notes.md"**: step 5's block is missing.
- **The upload is rejected right after a release**: the old version's train is closed, step 1.
- Signing, certificates, HTTP 401 and 403: [asc.md](asc.md) «Если что-то пошло не так».

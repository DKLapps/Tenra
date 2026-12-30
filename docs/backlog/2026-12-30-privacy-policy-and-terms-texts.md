---
status: blocked
type: content
priority: 1
size: m
created: 2026-12-30
updated: 2026-12-30
needs-owner: "прочитать и одобрить тексты политики и условий"
---
# The privacy policy and the terms fall behind what the app does

Why: the check of 2026-12-30 against the code found places where the policy
(`docs/public/privacy-policy.html`) says less than the app sends, and terms without a word on the
subscription. App Review reads both, and the review notes say "the privacy policy describes it".

Done when:
- the owner has read the wording below, and what they approved is on the site;
- parts marked **with 1.13** go out on its release day, the rest at once;
- "Last updated" is the day of the edit in each changed file (§8 of the policy promises it; the edits of 29 and
  30 December left it at December 22);
- the consent text in the app (`assistant.consent.message`, 12 languages) names the same things as point 1.

## Privacy policy

1. **§2, What is sent to Ten.** Missing: loans, deposits, regular payments, merchants, names in debts, how the
   app is set up, earlier messages of the chat. Replace "the transactions it needs, your savings goals, debts and
   assets by name, and the facts you asked it to remember" with:
   > the transactions and merchants it needs, your loans, deposits and regular payments, your savings goals, debts (with the person's name you gave) and assets by name, the facts you asked it to remember, how the app is set up (such as whether backups and reminders are on), and the earlier messages of the same chat
2. **§2, How far people get in the app.** The list reads as complete and is not. Replace "features used that day,
   and in Analytics the kinds of cards opened and the period chosen." with:
   > features used that day, in Analytics the kinds of cards opened and the period chosen, each record you make yourself (that it was made, never what it was), the form for a new record opened, filled in, saved or closed, what opened the app when it was not its icon (a reminder, a widget, a link or a file), the app's hints shown, how a question to Ten ended, what kind of draft Ten prepared (for example an expense, a budget or a goal) and whether it was saved or undone, the reason you pick under "Not right", the rating request, and whether you opened the app more than once in a week.

   The form, what opened the app and the hints are counted **with 1.13**; the rest already by 1.12.
3. **§2, PostHog.** After "the phone model." add:
   > For a record it also learns whether it was an expense or income and how it was made (in the form, by voice, through Ten, a shortcut or Apple Pay).

   The policy does not say where PostHog keeps the data: the app sends it to `us.i.posthog.com`, the United
   States. Add, with the period from the project's PostHog plan (not in the repository):
   > PostHog stores this data on servers in the United States for up to … .
4. **§2, Estimate from listings.** The residential complex, which narrows an address a lot, and other fields are not
   named. Replace "the country, city and district, and for a home its area, rooms, year, floor and condition, for
   land its area and use, for a car its make, model, year, mileage, engine and gearbox" with:
   > the country, region, city and district, and for a home its residential complex if you filled it in, area, rooms, year, type of building, floors, condition, plot and utilities, for commercial property its type, for land its area, use and utilities, for a car its make, model, generation, year, mileage, engine, fuel, gearbox, drive, steering side, condition and whether it is registered in the country
5. **§4, Currency rates.** The European Central Bank is a source too. New sentence:
   > from the jsDelivr CDN (with a Cloudflare mirror), the European Central Bank and the National Bank of Kazakhstan.
6. **§7, Deleting the app** (**with 1.13**: the counts of voice records and imported files are kept in the Keychain
   as well). Replace "except a count of Ten's free answers" with:
   > except the counts of what you used for free (Ten's answers, voice records and imported files)
7. **§1, Data Storage.** "savings goals and personal debts" becomes "savings goals, personal debts and assets".

## Terms of use

1. **§2.** "savings goals and personal debts" becomes "savings goals, personal debts and assets".
2. **§4, the third point.** Ten prepares more than it says:
   > Ten does not change your data by itself. What it prepares (records, their changes and deletions, categories, budgets, regular payments, goals, debts, assets, accounts and merchants) is saved only when you confirm it, and you can undo it afterwards. You are responsible for what you save.
3. **A new section after §4, the later ones move by one** (**with 1.13**: in 1.12 deposits, loans, debts and assets are
   closed without Pro):
   > **5. Tenra Pro.** Tenra is free to use within limits on how many accounts, deposits, loans, personal debts, assets, voice records, imported files and answers from Ten you can have. Tenra Pro lifts these limits. It is an auto-renewable subscription, monthly or annual, sold through the App Store at the price shown before you buy. If a free trial is offered, it turns into a paid subscription unless you cancel at least 24 hours before it ends. The subscription renews until you cancel it in the subscriptions of your Apple Account; deleting the app does not cancel it. Apple handles payments and refunds. We may change the free limits; what you already keep stays available.

Notes: both pages are in English only, while the app and the site speak Russian and Kazakh too; a translation is a
separate decision, tied to [the personal data law](2026-11-26-ten-kazakhstan-personal-data-law.md). The review notes
of [release-notes.md](../release-notes.md) list the counts and have to agree with points 2 and 3.

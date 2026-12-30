---
name: coredata-schema-bump
description: Bump the Tenra.xcdatamodeld CoreData schema version (new entity or attribute) — version-copy checklist, lightweight-migration rules, repository wiring. Use when adding or changing CoreData entities/attributes.
---

# CoreData Schema Bump Checklist

`Tenra.xcdatamodeld` is currently at v19 (v19 added the optional `AssetEntity.attributesData` and the Boolean `yieldOnShare` (default NO), an asset's characteristics for an estimate by listings as JSON (`AssetAttributes`, keyed by the valuation request's field names, keys of a later version kept), mapped by `AssetRepository`; its migration from v18 is pinned by `AssetsTests.aV18StoreOpensWithCharacteristics`; v18 added the optional `AssetEntity.transactionLinksData`, an asset's payments linked or removed by hand as JSON (`AssetTransactionLinks`), mapped by `AssetRepository`; its migration from v17 is pinned by `AssetsTests.aV17StoreOpensWithPaymentsByHand`; v17 added `AssetEntity`, assets: the purchase, the valuations and the category links as JSON, read and written only by `AssetRepository` under `AssetStore`, outside the facade; its migration from v16 is pinned by `AssetsTests.aV16StoreOpensWithAssets`; v16 added the optional `order` of `DebtEntity` and `RecurringSeriesEntity`, the person's place for a debt and a subscription in their lists, DesignKit 8.0.0's drag to reorder; v15 added `GoalEntity` and `DebtEntity`, savings goals and personal debts, read and written only by `GoalRepository` / `DebtRepository` under `GoalStore` / `DebtStore`, outside the facade; v14 added `AgentFactEntity`, the facts the assistant remembers, read and written only by `AgentFactStore` under `AgentMemory`, also outside the facade; v13 added `AgentThreadEntity`, the assistant's threads, read and written only by `AgentThreadStore` over `CoreDataStack`, outside the repository facade; v12 added `AccountEntity.includeInBalance` — accounts excluded from the Finances total + insights aggregates; v11 added `CategorySubcategoryLinkEntity.sortOrder`; v10 added `CategoryAggregateEntity.expenseAmount`). Bump checklist when adding an entity (additive — lightweight migration auto-handles):

1. `cp -r Tenra/CoreData/Tenra.xcdatamodeld/Tenra\ vN.xcdatamodel Tenra/CoreData/Tenra.xcdatamodeld/Tenra\ vN+1.xcdatamodel`, edit `contents` XML.
2. Update `Tenra/CoreData/Tenra.xcdatamodeld/.xccurrentversion` plist to point to vN+1.
3. Create `Tenra/CoreData/Entities/<Entity>+CoreDataClass.swift` + `<Entity>+CoreDataProperties.swift` (mirror `AccountAggregateEntity` for aggregate-style entities).
4. A sub-entity of accounts, transactions, categories or series: add load/save to the matching `Services/Repository/<Domain>Repository.swift`, then forward in `CoreDataRepository.swift`, then add no-op stubs in `UserDefaultsRepository.swift` and any test mocks. An entity of its own (as goals, debts, assets, Ten's threads): a repository under its store, outside the facade.
5. No backup-version constant to bump — `CloudBackupService.currentModelVersion` derives from the compiled model.

Lightweight migration only works for ADDITIVE changes (new entity, new optional attribute). Removing/renaming requires a mapping model — none in this project yet.

Reminder: the Xcode project uses file-system-synchronized groups, so the new `.swift` entity files need no `project.pbxproj` edits — creating them on disk is enough (see docs/architecture.md, «Where a file goes»).

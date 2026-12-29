//
//  FinanceToolkit+Assets.swift
//  Tenra
//
//  Ten's tools for assets and net worth (docs/domains/assets.md, docs/domains/assistant.md §3,
//  archive/plans/plan-assets.md §7). `get_assets` reads every held asset (and the latest sold ones) with the
//  app's own figures (AssetValuationMath through AssetStore: the value, the gain, the growth a
//  year, the share, the loan, rent and upkeep, out of date); `get_net_worth` gives its parts
//  (NetWorthCalculator) and its months (the net worth insight). `draft_asset` and
//  `draft_asset_valuation` file drafts the person saves on the confirm card, through AssetStore.
//  New assets are Tenra Pro: without it `draft_asset` says so. A valuation can come from an area
//  and a price per unit the person found in listings: the phone multiplies them, never the
//  model; or from `estimate_asset_value`, which asks the server to find comparable listings
//  (POST /v1/valuation, AgentValuationTransport) and gives the median and range in the asset's
//  currency. Input shapes are the contract in server/assistant/src/tools.ts.
//

import Foundation

extension FinanceToolkit {
    /// Sold assets listed by `get_assets`, the latest sale first.
    static let soldAssetsListed = 5

    /// Months of net worth `get_net_worth` gives for a chart.
    static let netWorthMonthsListed = 12

    // MARK: - Read

    /// `get_assets`: the held assets (and the latest sold ones) with their value, the day it was
    /// set, whether it is an estimate or out of date, the purchase, the gain and growth a year,
    /// the share and the loan, rent and upkeep over 12 months and the yield; the owned value in
    /// the base currency, and what the held ones counted in net worth come to.
    func assetsResult() async throws -> AgentToolOutput {
        guard let assets else { return .failure(Self.notYet("get_assets")) }
        await assets.load()
        await loadMissingRates(assets.assets.map(\.currency))
        let today = now()
        let base = store.baseCurrency
        let rates = RateSnapshot()
        var total = 0.0
        var gainTotal = 0.0
        var hasGain = false
        var missingRates: Set<String> = []

        let listed = assets.held + assets.sold.prefix(Self.soldAssetsListed)
        let items: [JSONValue] = listed.map { asset in
            let summary = assets.summary(for: asset, today: today)
            let income = assets.incomeSummary(for: asset, today: today)
            let ownedBase = Self.inBase(summary.ownedValue, asset.currency, base, rates)
            let counted = !asset.isSold && asset.includeInNetWorth
            if counted {
                if let owned = ownedBase.numberValue {
                    total += owned
                    if let gain = summary.gain, let gainBase = Self.inBase(gain * min(1, max(0, asset.ownershipShare)), asset.currency, base, rates).numberValue {
                        gainTotal += gainBase
                        hasGain = true
                    }
                } else {
                    missingRates.insert(asset.currency)
                }
            }
            let number = { (value: Double?) in value.map { JSONValue.number(FinanceToolkitCompute.round2($0)) } ?? .null }
            let percent = { (value: Double?) in value.map { JSONValue.number(($0 * 10).rounded() / 10) } ?? .null }
            let day = { (date: Date?) in date.map { JSONValue.string(FastDateParser.string(from: $0)) } ?? .null }
            let characteristics = Self.characteristics(of: asset)
            let missing: [JSONValue] = asset.isSold ? [] : asset.attributes.missing(for: asset.kind).map { group in
                JSONValue.string(group.map(\.rawValue).joined(separator: " or "))
            }
            // Typed up front: a literal this long is slow to infer from the return alone.
            let row: [String: JSONValue] = [
                "id": .string(asset.id),
                "name": .string(asset.name),
                "kind": .string(asset.kind.rawValue),
                "currency": .string(asset.currency),
                "value": .number(FinanceToolkitCompute.round2(summary.value)),
                "value_base": Self.inBase(summary.value, asset.currency, base, rates),
                "valued_on": day(summary.valuedOn),
                "is_estimate": .bool(summary.isEstimate),
                "out_of_date": .bool(AssetValuationMath.isStale(asset, today: today, calendar: calendar)),
                "purchase_price": number(asset.purchasePrice),
                "purchase_date": day(asset.purchaseDate),
                "gain": number(summary.gain),
                "gain_percent": percent(summary.gainPercent),
                "annual_growth_percent": percent(summary.annualGrowthPercent),
                "depreciation_percent_a_year": percent(AssetValuationMath.depreciationRate(of: asset).map { $0 * 100 }),
                // The wear ahead at that rate (the hero's dashed tail and "In 3 years").
                "value_in_3_years": number(AssetValuationMath.forecast(of: asset, today: today, calendar: calendar)?.value),
                "share_percent": .number((min(1, max(0, asset.ownershipShare)) * 100).rounded()),
                "owned_value": .number(FinanceToolkitCompute.round2(summary.ownedValue)),
                "owned_value_base": ownedBase,
                "loan_left": number(summary.loanRemaining),
                "own_money_in_it": number(summary.equity),
                "rent_last_12_months": number(income.rentYear),
                "upkeep_last_12_months": number(income.upkeepYear),
                "rental_yield_percent": percent(income.yieldPercent),
                // The yield and the full result are of the user's share, not the whole asset.
                "yield_of_share": .bool(asset.yieldOnShare && asset.ownershipShare < 1),
                "full_result": number(income.fullResult),
                "counted_in_net_worth": .bool(counted),
                "sold": .bool(asset.isSold),
                "sold_on": day(asset.soldAt),
                // Saved in its form (v19): what estimate_asset_value sends without being told.
                "characteristics": characteristics.isEmpty ? .null : .object(characteristics),
                "missing_for_estimate": .array(missing),
            ]
            return .object(row)
        }
        return .success([
            "assets": .array(items),
            "total_base": .number(FinanceToolkitCompute.round2(total)),
            "gain_base": hasGain ? .number(FinanceToolkitCompute.round2(gainTotal)) : .null,
            "currency": .string(base),
            "missing_rates": .array(missingRates.sorted().map(JSONValue.string)),
        ])
    }

    /// `get_net_worth`: money on the accounts, the assets, what others owe, the loans and what
    /// the person owes, in the base currency (NetWorthCalculator, as the net worth insight), as
    /// lines for a chart and as fields for metrics; and net worth at the end of each of the last
    /// months, when the insights have computed them.
    func netWorthResult() async throws -> AgentToolOutput {
        if let assets { await assets.load() }
        if let debts { await debts.load() }
        let base = store.baseCurrency
        let holdings = NetWorthCalculator.Holdings(
            assets: assets?.netWorthHoldings ?? [],
            owedToMe: debts?.netWorthHoldings(.owedToMe) ?? [],
            iOwe: debts?.netWorthHoldings(.iOwe) ?? []
        )
        await loadMissingRates(
            store.accounts.map(\.currency) + (holdings.assets + holdings.owedToMe + holdings.iOwe).map(\.currency)
        )
        let rates = RateSnapshot()
        let balances = store.balanceCoordinator.balances
        let stored = Dictionary(store.accounts.map { ($0.id, $0.balance) }, uniquingKeysWith: { first, _ in first })
        var missingRates: Set<String> = []
        // A currency without a rate stays out of the total, never counted as its own amount.
        let result = NetWorthCalculator.compute(
            accounts: store.accounts,
            balanceFor: { balances[$0] ?? stored[$0] ?? 0 },
            holdings: holdings,
            baseCurrency: base,
            convert: { amount, from, to in
                if let converted = rates.convert(amount, from: from, to: to) { return converted }
                missingRates.insert(from)
                return 0
            }
        )

        let lines: [JSONValue] = result.lines
            .filter { $0.kind == .money || $0.amount > 0 }
            .map { line -> JSONValue in
                // The key in whole (an interpolated LocalizationValue looks up `row.%@`).
                let labelKey = "insights.formula.netWorth.row.\(line.kind.rawValue)"
                return [
                    "key": .string(Self.wire(line.kind)),
                    "label": .string(String(localized: String.LocalizationValue(labelKey))),
                    "total": .number(FinanceToolkitCompute.round2(line.amount)),
                    "subtracted": .bool(line.kind.isLiability),
                ]
            }

        var history: [JSONValue] = []
        if let insight = insights?.precomputedInsight(id: "net_worth", granularity: .month),
           case .netWorth(let detail) = insight.detailData {
            history = detail.points.suffix(Self.netWorthMonthsListed).compactMap { point in
                point.cumulativeBalance.map { value in
                    [
                        "key": .string(point.key),
                        "label": .string(InsightGranularity.month.headingLabel(for: point.key)),
                        "total": .number(FinanceToolkitCompute.round2(value)),
                    ]
                }
            }
        }

        var fields: [String: JSONValue] = [
            "currency": .string(base),
            "net_worth": .number(FinanceToolkitCompute.round2(result.total)),
            "lines": .array(lines),
            "history": .array(history),
            "missing_rates": .array(missingRates.sorted().map(JSONValue.string)),
        ]
        for kind in NetWorthCalculator.Line.Kind.allCases {
            fields[Self.wire(kind)] = .number(FinanceToolkitCompute.round2(result.amount(kind)))
        }
        if history.isEmpty {
            fields["history_note"] = "The months are not computed yet. Show the lines, not a chart."
        }
        return .success(.object(fields))
    }

    // MARK: - Draft an asset

    private struct DraftAssetInput: Decodable {
        let name: String
        let kind: String
        let currency: String?
        let purchasePrice: Double?
        let purchaseDate: String?
        let value: Double?
        let sharePercent: Double?
        let loanAccount: String?

        enum CodingKeys: String, CodingKey {
            case name, kind, currency, value
            case purchasePrice = "purchase_price"
            case purchaseDate = "purchase_date"
            case sharePercent = "share_percent"
            case loanAccount = "loan_account"
        }
    }

    /// `draft_asset`: something the person owns, with what they paid and when (if they know) and
    /// what it is worth now (a valuation of today through Ten), their share and the loan it was
    /// bought with. Past the free plan's asset it needs Tenra Pro: the answer says so and points
    /// to remembering it as a fact.
    func draftAsset(_ input: JSONValue) async throws -> AgentToolOutput {
        guard let drafts, let assets else { return .failure(Self.notYet("draft_asset")) }
        guard FreeLimit.assets.allowsAnother(kept: assets.held.count, isPro: isPro()) else {
            throw FinanceToolError(message: "The free plan keeps \(FreeLimit.assets.count) asset, this user already has it and does not have Tenra Pro. Say so in one sentence (they can turn Pro on in the app), and offer to remember it as a fact with draft_fact instead.")
        }
        let args = try input.decoded(as: DraftAssetInput.self)
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw FinanceToolError(message: "name is required.") }
        guard let kind = AssetKind(rawValue: args.kind) else {
            throw FinanceToolError(message: "kind must be one of \(AssetKind.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        let price = try Self.positiveOrNil(args.purchasePrice, field: "purchase_price")
        let value = try Self.positiveOrNil(args.value, field: "value")
        guard price != nil || value != nil else {
            throw FinanceToolError(message: "Give value (what it is worth now) or purchase_price, or both. If the user said neither, ask them in one sentence instead of drafting.")
        }
        var purchaseDate: Date?
        if let raw = args.purchaseDate, !raw.isEmpty {
            guard price != nil else { throw FinanceToolError(message: "purchase_date goes with purchase_price.") }
            purchaseDate = calendar.startOfDay(for: try pastOrToday(raw, field: "purchase_date"))
        }
        var share = 1.0
        if let percent = args.sharePercent {
            guard percent.isFinite, percent > 0, percent <= 100 else { throw FinanceToolError(message: "share_percent must be above 0 and at most 100.") }
            share = percent / 100
        }
        var loan: Account?
        if let reference = args.loanAccount, !reference.isEmpty {
            guard let named = resolveAccount(reference, in: store.accounts.filter(\.isLoan)) else {
                throw FinanceToolError(message: "Unknown loan account \(reference). Use a loan account id from <app_context>.")
            }
            loan = named
        }
        let currency = args.currency.map { $0.uppercased() }.flatMap { $0.isEmpty ? nil : $0 } ?? store.baseCurrency

        var asset = Asset(
            name: name,
            kind: kind,
            currency: currency,
            purchaseDate: purchaseDate,
            purchasePrice: price,
            ownershipShare: share,
            linkedLoanAccountId: loan?.id,
            createdAt: now()
        )
        // What it is worth now is a valuation of today, unless it is the price of a purchase
        // made today (as the form does).
        if let value {
            asset = AssetEditing.applying(value: value, to: asset, isNew: true, today: now(), source: .assistant, calendar: calendar)
        }
        let summary = AssetValuationMath.summary(of: asset, today: now(), calendar: calendar)
        let id = drafts.add([.asset(asset)])
        return .success([
            "draft_id": .string(id),
            "name": .string(name),
            "kind": .string(kind.rawValue),
            "currency": .string(currency),
            "value": .number(FinanceToolkitCompute.round2(summary.value)),
            "purchase_price": price.map(JSONValue.number) ?? .null,
            "purchase_date": purchaseDate.map { JSONValue.string(FastDateParser.string(from: $0)) } ?? .null,
            "gain": summary.gain.map { JSONValue.number(FinanceToolkitCompute.round2($0)) } ?? .null,
            "gain_percent": summary.gainPercent.map { JSONValue.number(($0 * 10).rounded() / 10) } ?? .null,
            "annual_growth_percent": summary.annualGrowthPercent.map { JSONValue.number(($0 * 10).rounded() / 10) } ?? .null,
            "share_percent": .number((share * 100).rounded()),
            "loan_account_id": loan.map { JSONValue.string($0.id) } ?? .null,
            "saved": false,
        ])
    }

    // MARK: - Draft a valuation

    private struct DraftValuationInput: Decodable {
        let asset: String
        let value: Double?
        let area: Double?
        let pricePerUnit: Double?
        let date: String?
        let note: String?

        enum CodingKeys: String, CodingKey {
            case asset, value, area, date, note
            case pricePerUnit = "price_per_unit"
        }
    }

    /// `draft_asset_valuation`: what a held asset is worth on a day (today by default), in its
    /// currency: a value, or an area times a price per unit the person found in listings,
    /// multiplied here. Assets kept after Pro ends stay open to value.
    func draftAssetValuation(_ input: JSONValue) async throws -> AgentToolOutput {
        guard let drafts, let assets else { return .failure(Self.notYet("draft_asset_valuation")) }
        await assets.load()
        let args = try input.decoded(as: DraftValuationInput.self)
        let reference = args.asset.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let asset = assets.asset(id: reference) ?? assets.assets.first(where: { $0.name.lowercased() == reference.lowercased() }) else {
            throw FinanceToolError(message: "Unknown asset \(reference). Use an asset id from <app_context>.")
        }
        guard !asset.isSold else {
            throw FinanceToolError(message: "\(asset.name) is sold: its value is the sale price, changed on its screen.")
        }
        let value: Double
        var area: Double?
        var unitPrice: Double?
        if let given = try Self.positiveOrNil(args.value, field: "value") {
            value = FinanceToolkitCompute.round2(given)
        } else if let size = try Self.positiveOrNil(args.area, field: "area"),
                  let price = try Self.positiveOrNil(args.pricePerUnit, field: "price_per_unit") {
            value = FinanceToolkitCompute.round2(size * price)
            area = size
            unitPrice = price
        } else {
            throw FinanceToolError(message: "Give value, or area and price_per_unit (for example square metres and the price of one in listings). If the user has not said, ask them.")
        }
        let date = try pastOrToday(args.date, field: "date")
        let note = args.note.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let before = assets.summary(for: asset, today: now())
        let valuation = AssetValuation(date: date, value: value, source: .assistant, note: note)
        var after = asset
        after.valuations.append(valuation)
        let summaryAfter = AssetValuationMath.summary(of: after, today: now(), calendar: calendar)
        let change = value - before.value
        let id = drafts.add([.assetValuation(assetId: asset.id, valuation)])
        return .success([
            "draft_id": .string(id),
            "asset_id": .string(asset.id),
            "name": .string(asset.name),
            "currency": .string(asset.currency),
            "value": .number(value),
            "area": area.map(JSONValue.number) ?? .null,
            "price_per_unit": unitPrice.map(JSONValue.number) ?? .null,
            "date": .string(FastDateParser.string(from: date)),
            "previous_value": .number(FinanceToolkitCompute.round2(before.value)),
            "change": .number(FinanceToolkitCompute.round2(change)),
            "change_percent": before.value > 0 ? .number((change / before.value * 1000).rounded() / 10) : .null,
            "gain_after": summaryAfter.gain.map { JSONValue.number(FinanceToolkitCompute.round2($0)) } ?? .null,
            "note": note.map(JSONValue.string) ?? .null,
            "saved": false,
        ])
    }

    // MARK: - Estimate from listings

    /// Listings of an estimate the model sees.
    static let valuationListingsListed = 6

    /// `estimate_asset_value`: what a held asset is worth by comparable listings, from the server
    /// (a web search, the median and quartiles in code), in the market's currency and in the
    /// asset's, against its value in the app. Nothing is saved: the model offers
    /// `draft_asset_valuation` with the value.
    func estimateAssetValue(_ input: JSONValue) async throws -> AgentToolOutput {
        guard let assets, let valuation else { return .failure(Self.notYet("estimate_asset_value")) }
        await assets.load()
        guard let fields = input.objectValue,
              let reference = fields["asset"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !reference.isEmpty else {
            throw FinanceToolError(message: "asset is required: an asset id from <app_context>.")
        }
        guard let asset = assets.asset(id: reference) ?? assets.assets.first(where: { $0.name.lowercased() == reference.lowercased() }) else {
            throw FinanceToolError(message: "Unknown asset \(reference). Use an asset id from <app_context>.")
        }
        guard !asset.isSold else {
            throw FinanceToolError(message: "\(asset.name) is sold: its value is the sale price, changed on its screen.")
        }

        // The kind is the asset's; the country the model's, else the one saved, else the phone's
        // region. The characteristics saved in its form (v19), with what the user said in the
        // chat over them; a value of the wrong type or range, or of another kind, is left out:
        // the server would refuse the whole request.
        let country = AssetEstimateRequest.country(fields["country"]?.stringValue, attributes: asset.attributes)
        let merged = AssetEstimateRequest.attributes(asset.attributes, kind: asset.kind, overrides: fields)
        let missing = merged.missing(for: asset.kind)
        guard missing.isEmpty else {
            let names = missing.map { $0.map(\.rawValue).joined(separator: " or ") }.joined(separator: ", ")
            throw FinanceToolError(message: "To estimate \(asset.name) the search needs \(names). Ask the user for it in one short question, then call estimate_asset_value again with it.")
        }
        let description = AssetEstimateRequest.body(kind: asset.kind, attributes: merged, country: country)

        let answer: JSONValue
        do {
            answer = try await valuation.valuation(asset: description)
        } catch let error as AgentServerError {
            throw FinanceToolError(message: Self.valuationRefusal(error))
        } catch {
            throw FinanceToolError(message: "The search for listings could not be reached (\(error.localizedDescription)). Say so in one sentence and suggest trying again later.")
        }

        let market = answer["currency"]?.stringValue
        await loadMissingRates([asset.currency] + (market.map { [$0] } ?? []))
        let rates = RateSnapshot()
        func inAssetCurrency(_ key: String) -> JSONValue {
            guard let amount = answer[key]?.numberValue, let market else { return .null }
            let converted = market == asset.currency ? amount : rates.convert(amount, from: market, to: asset.currency)
            return converted.map { JSONValue.number(FinanceToolkitCompute.round2($0)) } ?? .null
        }
        let value = inAssetCurrency("value")
        let current = assets.summary(for: asset, today: now()).value
        var change: JSONValue = .null
        if let estimated = value.numberValue, current > 0 {
            change = .number(((estimated - current) / current * 1000).rounded() / 10)
        }
        // A market currency the phone has no rate for: its figures stay in it.
        var missingRates: [JSONValue] = []
        if let market, answer["value"]?.numberValue != nil, value == .null {
            missingRates = [.string(market)]
        }

        let found = answer["listings"]?.arrayValue ?? []
        let sites = Array(Set(found.compactMap { $0["site"]?.stringValue })).sorted()
        let listings: [JSONValue] = found.prefix(Self.valuationListingsListed).map { item -> JSONValue in
            let row: [String: JSONValue] = [
                "site": item["site"] ?? .null,
                "price": item["price"] ?? .null,
                "currency": item["currency"] ?? .null,
                "size_m2": item["size_m2"] ?? .null,
                "land_ares": item["land_ares"] ?? .null,
                "rooms": item["rooms"] ?? .null,
                "year": item["year"] ?? .null,
                "mileage_km": item["mileage_km"] ?? .null,
            ]
            return .object(row)
        }
        var left: JSONValue = .null
        if let limit = answer.value(atPath: "quota.limit")?.numberValue, let used = answer.value(atPath: "quota.used")?.numberValue {
            left = .number(max(0, limit - used))
        }

        // Typed up front: a literal this long is slow to infer from the return alone.
        let row: [String: JSONValue] = [
            "status": answer["status"] ?? "insufficient",
            "reason": answer["reason"] ?? .null,
            "asset_id": .string(asset.id),
            "name": .string(asset.name),
            "market_currency": market.map(JSONValue.string) ?? .null,
            "value": answer["value"] ?? .null,
            "low": answer["low"] ?? .null,
            "high": answer["high"] ?? .null,
            "asset_currency": .string(asset.currency),
            "value_in_asset_currency": value,
            "low_in_asset_currency": inAssetCurrency("low"),
            "high_in_asset_currency": inAssetCurrency("high"),
            "current_value": .number(FinanceToolkitCompute.round2(current)),
            "change_percent": change,
            "count": answer["count"] ?? 0,
            "accuracy": answer["accuracy"] ?? .null,
            "basis": answer["basis"] ?? .null,
            "per_unit": answer["per_unit"] ?? .null,
            "sites": .array(sites.map(JSONValue.string)),
            "listings": .array(listings),
            // Asking prices: a sale usually goes for less.
            "asking_prices": true,
            "searched_at": answer["searched_at"] ?? .null,
            "estimates_left": left,
            "missing_rates": .array(missingRates),
        ]
        return .success(.object(row))
    }

    /// An asset's saved characteristics as get_assets lists them: the fields the valuation
    /// request takes for its kind, and its country.
    static func characteristics(of asset: Asset) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for (key, value) in asset.attributes.request(for: asset.kind) {
            result[key] = AssetEstimateRequest.jsonValue(value)
        }
        if let country = asset.attributes.country, !result.isEmpty {
            result["country"] = .string(country)
        }
        return result
    }

    /// What the model is told when the server refuses an estimate, with what to do instead.
    static func valuationRefusal(_ error: AgentServerError) -> String {
        switch error {
        case .disabled:
            return "Estimating from listings is not switched on yet. Say so in one sentence and value it the other way: the area and a price per square metre from listings (draft_asset_valuation)."
        case .quotaExceeded(let limit):
            let count = limit.map { " (\($0))" } ?? ""
            return "The user has used this month's estimates from listings\(count). Say so in one sentence and offer the other way: the area and a price per square metre from listings."
        case .invalidRequest(let reason):
            return "The estimate needs \(reason ?? "more about the asset"), or that field does not fit this kind of asset: ask the user for what is missing, then call estimate_asset_value again."
        case .regionUnavailable:
            return "Estimating from listings is not available in the user's region. Offer the other way: the area and a price per square metre from listings."
        case .busy, .http, .entitlementUnavailable:
            return "The search for listings failed for now. Say so in one sentence and suggest trying again later."
        case .notConfigured, .unauthorized, .attestation:
            return "Estimating from listings is not available on this device right now. Offer the other way: the area and a price per square metre from listings."
        }
    }

    // MARK: - Describe

    /// What an asset or valuation draft will write (FinanceToolkit.describe).
    func describeAsset(_ operation: AgentDraftOperation) -> JSONValue {
        switch operation {
        case .asset(let asset):
            return [
                "type": "asset",
                "name": .string(asset.name),
                "kind": .string(asset.kind.rawValue),
                "currency": .string(asset.currency),
                "purchase_price": asset.purchasePrice.map(JSONValue.number) ?? .null,
                "purchase_date": asset.purchaseDate.map { JSONValue.string(FastDateParser.string(from: $0)) } ?? .null,
                "value": AssetValuationMath.latestValuation(of: asset).map { JSONValue.number($0.value) } ?? .null,
                "share_percent": .number((asset.ownershipShare * 100).rounded()),
            ]
        case .assetValuation(let assetId, let valuation):
            return [
                "type": "asset_valuation",
                "asset_id": .string(assetId),
                "name": assets?.asset(id: assetId).map { JSONValue.string($0.name) } ?? .null,
                "value": .number(valuation.value),
                "date": .string(FastDateParser.string(from: valuation.date)),
                "note": valuation.note.map(JSONValue.string) ?? .null,
            ]
        default:
            return .null
        }
    }

    // MARK: - Helpers

    /// A net worth line as the tools name it.
    static func wire(_ kind: NetWorthCalculator.Line.Kind) -> String {
        switch kind {
        case .money: "money"
        case .assets: "assets"
        case .owedToMe: "owed_to_me"
        case .loans: "loans"
        case .iOwe: "i_owe"
        }
    }

    /// nil stays nil; a number must be finite and above zero.
    private static func positiveOrNil(_ value: Double?, field: String) throws -> Double? {
        guard let value else { return nil }
        guard value.isFinite, value > 0 else { throw FinanceToolError(message: "\(field) must be positive.") }
        return value
    }
}

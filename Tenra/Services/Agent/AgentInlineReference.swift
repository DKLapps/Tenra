//
//  AgentInlineReference.swift
//  Tenra
//
//  What a `ten:` link inside Ten's reply text stands for (docs/plans/2026-12-11-ten-reply-ui.md
//  §4.2): the model writes a Markdown link, `[Cafes](ten:cat/<id>)`, and the phone draws it as a
//  capsule, a value or a change (AssistantInlineTokens). A figure comes from a tool result by
//  reference, as in a metric block, so the text never carries a made-up number. A link that does
//  not parse, or names nothing the phone knows, stays its text.
//
//  ten:cat/<id>                      a category from <app_context>
//  ten:sub/<id>                      a subcategory
//  ten:acc/<id>                      an account
//  ten:merchant/<name>               a merchant, its name percent-encoded
//  ten:date/<yyyy-MM-dd>             a day, in the app's date format
//  ten:amt/<result_id>/<path>        an amount from a tool result
//  ten:delta/<result_id>/<path>[?good=down]  a change in percent; good=down when a rise is bad
//  ten:open/<destination>[/<id>]     a screen, as an `open` block
//

import Foundation

nonisolated enum AgentInlineReference: Equatable, Sendable {
    case category(String)
    case subcategory(String)
    case account(String)
    case merchant(String)
    case date(String)
    case amount(source: String, path: String)
    case change(source: String, path: String, riseIsGood: Bool)
    case open(AgentDestination, targetId: String?)

    static let scheme = "ten"

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        // "ten:amt/r2/total?good=down" → "amt/r2/total", "good=down"
        var rest = String(url.absoluteString.dropFirst(Self.scheme.count + 1))
        var query = ""
        if let mark = rest.firstIndex(of: "?") {
            query = String(rest[rest.index(after: mark)...])
            rest = String(rest[..<mark])
        }
        let parts = rest.split(separator: "/", omittingEmptySubsequences: true).map {
            String($0).removingPercentEncoding ?? String($0)
        }
        guard let kind = parts.first, parts.count >= 2 else {
            return nil
        }
        let value = parts[1]
        switch kind {
        case "cat": self = .category(value)
        case "sub": self = .subcategory(value)
        case "acc": self = .account(value)
        case "merchant":
            let name = parts.dropFirst().joined(separator: "/").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            self = .merchant(name)
        case "date":
            guard FastDateParser.date(from: value) != nil else { return nil }
            self = .date(value)
        case "amt":
            guard parts.count == 3 else { return nil }
            self = .amount(source: value, path: parts[2])
        case "delta":
            guard parts.count == 3 else { return nil }
            let riseIsBad = query.split(separator: "&").contains { $0.lowercased() == "good=down" }
            self = .change(source: value, path: parts[2], riseIsGood: !riseIsBad)
        case "open":
            guard let destination = AgentDestination(rawValue: value) else { return nil }
            self = .open(destination, targetId: parts.count > 2 ? parts[2] : nil)
        default:
            return nil
        }
    }

    /// A figure from a tool result: an amount with its currency, or a percent.
    enum Figure: Equatable {
        case amount(Double, currency: String)
        case percent(Double)
        case count(Double)
    }

    /// The figure an `amt` or `delta` link points at; nil when the result or the path is not
    /// there, or the path leads to something other than a number.
    static func figure(source: String, path: String, results: [String: JSONValue]) -> Figure? {
        guard let result = results[source], let number = result.value(atPath: path)?.numberValue else { return nil }
        switch AgentReplyData.kind(ofPath: path) {
        case .percent: return .percent(number)
        case .count: return .count(number)
        case .amount:
            guard let currency = AgentReplyData.currency(of: result, atPath: path) else { return nil }
            return .amount(number, currency: currency)
        }
    }
}

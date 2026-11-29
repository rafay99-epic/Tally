import Foundation

/// What an account spent over a span, from `/alpha/usage/summary`. Account-wide: every client
/// (CLI, desktop app, OpenCode) counts, but there is no per-model split.
public struct Spend: Hashable, Sendable {
    public let cost: Double
    public let tokensIn: Int
    public let tokensOut: Int
    public let requests: Int

    public init(cost: Double, tokensIn: Int, tokensOut: Int, requests: Int) {
        self.cost = cost
        self.tokensIn = tokensIn
        self.tokensOut = tokensOut
        self.requests = requests
    }
}

/// One assistant turn from the `cmd` CLI's local session logs. Carries the model, which the
/// API does not; does not carry the account, which the logs do not record.
public struct Turn: Hashable, Sendable {
    public let at: Date
    public let model: String
    public let cost: Double
    public let tokensIn: Int
    public let tokensOut: Int
    public let cacheRead: Int

    public init(at: Date, model: String, cost: Double, tokensIn: Int, tokensOut: Int, cacheRead: Int) {
        self.at = at
        self.model = model
        self.cost = cost
        self.tokensIn = tokensIn
        self.tokensOut = tokensOut
        self.cacheRead = cacheRead
    }
}

/// Turns added up for one model.
public struct ModelUsage: Hashable, Sendable, Identifiable {
    public let model: String
    public let cost: Double
    public let tokens: Int
    public let turns: Int
    /// Share of input tokens served from cache, 0...1.
    public let cacheHitRate: Double

    public init(model: String, cost: Double, tokens: Int, turns: Int, cacheHitRate: Double) {
        self.model = model
        self.cost = cost
        self.tokens = tokens
        self.turns = turns
        self.cacheHitRate = cacheHitRate
    }

    public var id: String { model }

    /// `glm-5.3-flash` from `z-ai/glm-5.3-flash`.
    public var name: String { Self.name(of: model) }

    /// A model id without its provider prefix.
    public static func name(of model: String) -> String {
        String(model.split(separator: "/").last ?? Substring(model))
    }

    /// `z-ai` from `z-ai/glm-5.3-flash`; nil without a provider prefix.
    public var provider: String? {
        model.contains("/") ? String(model.split(separator: "/").first ?? "") : nil
    }

    /// Groups turns by model, most expensive first (then most tokens, for free models).
    public static func summarize(_ turns: some Sequence<Turn>) -> [ModelUsage] {
        Dictionary(grouping: turns, by: \.model).map { model, turns in
            let input = turns.reduce(0) { $0 + $1.tokensIn }
            let cached = turns.reduce(0) { $0 + $1.cacheRead }
            return ModelUsage(
                model: model,
                cost: turns.reduce(0) { $0 + $1.cost },
                tokens: input + turns.reduce(0) { $0 + $1.tokensOut },
                turns: turns.count,
                cacheHitRate: input > 0 ? min(Double(cached) / Double(input), 1) : 0
            )
        }
        .sorted { ($0.cost, $0.tokens) > ($1.cost, $1.tokens) }
    }
}

import Foundation
import Observation
import TallyModels
import TallyWire

/// Spend and tokens per model from the `cmd` CLI's local logs on this Mac, machine-wide. The
/// engine reads the logs on every refresh; this only picks the span to show.
@MainActor @Observable
public final class ModelUsageStore {
    public enum Span: String, CaseIterable, Identifiable, Sendable {
        case today = "Today"
        case week = "7 days"
        case month = "30 days"
        public var id: Self { self }
    }

    public var span: Span = .week
    public let isScanning = false
    private let engine: EngineStore

    public init(engine: EngineStore) {
        self.engine = engine
    }

    private var rows: [WireUsageRow] {
        guard let models = engine.snapshot?.models else { return [] }
        return switch span {
        case .today: models.today
        case .week: models.week
        case .month: models.month
        }
    }

    /// Per-model totals for the selected span, most expensive first.
    public var models: [ModelUsage] {
        rows.map { ModelUsage(model: $0.id, cost: $0.cost, tokens: Int($0.tokens), turns: Int($0.turns), cacheHitRate: $0.cacheHitRate) }
    }

    public var total: Double { rows.reduce(0) { $0 + $1.cost } }
    public var defaultModel: String? { engine.snapshot?.defaultModel }
    /// When the CLI last answered, to explain an empty or old breakdown.
    public var lastTurn: Date? { engine.snapshot?.lastTurn.map(date) }

    /// The engine scans on every refresh; opening the panel already asks it to refresh if stale.
    public func refresh() async {}
}

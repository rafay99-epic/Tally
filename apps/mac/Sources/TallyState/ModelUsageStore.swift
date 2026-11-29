import Foundation
import Observation
import TallyModels
import TallyWire

/// Spend, turns and cache hits per model or project from the `cmd` CLI's logs on this Mac,
/// machine-wide (the logs don't record the account). The engine reads the logs on every refresh;
/// this picks the span and table to show and says whether the logs could be read.
@MainActor @Observable
public final class ModelUsageStore {
    public enum Span: String, CaseIterable, Identifiable, Sendable {
        case today = "Today"
        case week = "7 days"
        case month = "30 days"
        public var id: Self { self }
    }

    public enum Table: String, CaseIterable, Identifiable, Sendable {
        case models = "Models"
        case projects = "Projects"
        public var id: Self { self }
    }

    /// Whether there is anything to show, and if not, why.
    public enum Logs: Hashable, Sendable {
        /// The engine hasn't scanned yet and has no saved turns.
        case firstLoad
        case ok
        /// No `~/.commandcode/projects` yet: the CLI never ran here.
        case missing
        /// The folder's permissions refuse Tally.
        case denied(path: String)
        /// The OS privacy settings refuse Tally.
        case blocked(path: String)
    }

    /// One row of the table.
    public struct Row: Hashable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let cost: Double
        public let turns: Int
        /// Share of input tokens served from cache, 0...1.
        public let cacheHitRate: Double
        public let costPerTurn: Double
    }

    public var span: Span = .week
    public var table: Table = .models
    /// "3 more" opened.
    public var showsAll = false
    /// The card folded to its header.
    public var isCollapsed = false
    private let engine: EngineStore

    public init(engine: EngineStore) {
        self.engine = engine
    }

    public var logs: Logs {
        // Turns already saved show while the engine's first scan runs; only a truly first read waits.
        guard let snapshot = engine.snapshot, snapshot.lastRefresh != nil || snapshot.lastTurn != nil else { return .firstLoad }
        return switch snapshot.cmdLogs.state {
        case "denied": .denied(path: snapshot.cmdLogs.path)
        case "blocked": .blocked(path: snapshot.cmdLogs.path)
        case "missing": .missing
        default: .ok
        }
    }

    /// Rows for the selected span and table, most expensive first.
    public var rows: [Row] {
        guard let snapshot = engine.snapshot else { return [] }
        let breakdown = table == .models ? snapshot.models : snapshot.projects
        let rows = switch span {
        case .today: breakdown.today
        case .week: breakdown.week
        case .month: breakdown.month
        }
        return rows.map { Row(id: $0.id, name: $0.name, cost: $0.cost, turns: Int($0.turns), cacheHitRate: $0.cacheHitRate, costPerTurn: $0.costPerTurn) }
    }

    /// The span's spend; models and projects both add up to it.
    public var total: Double { rows.reduce(0) { $0 + $1.cost } }

    /// The CLI's default model from its config, such as `z-ai/glm-5.3-flash`.
    public var defaultModel: String? { engine.snapshot?.defaultModel }
    /// When the CLI last answered, to explain an empty or old breakdown.
    public var lastTurn: Date? { engine.snapshot?.lastTurn.map(date) }

    /// Re-reads now (Try again after fixing access).
    public func retry() {
        engine.send("refresh")
    }
}

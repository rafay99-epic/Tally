import Foundation
import Observation
import TallyModels
import TallyServices

/// Spend and tokens per model, from the `cmd` CLI's local logs on this Mac. The logs don't say
/// which account a turn used, so this is a machine-wide view next to the per-account cards.
/// Refreshed when the panel opens, never in the background.
@MainActor @Observable
public final class ModelUsageStore {
    public enum Span: String, CaseIterable, Identifiable, Sendable {
        case today = "Today"
        case week = "7 days"
        case month = "30 days"

        public var id: Self { self }

        func start(from now: Date, calendar: Calendar = .current) -> Date {
            let midnight = calendar.startOfDay(for: now)
            return switch self {
            case .today: midnight
            case .week: calendar.date(byAdding: .day, value: -6, to: midnight) ?? midnight
            case .month: calendar.date(byAdding: .day, value: -29, to: midnight) ?? midnight
            }
        }
    }

    public var span: Span = .week
    public private(set) var turns: [Turn] = []
    /// The CLI's default model, from its config.
    public private(set) var defaultModel: String?
    public private(set) var isScanning = false

    private let scanner: CLILogScanner
    private let readDefaultModel: @Sendable () -> String?
    private let now: @Sendable () -> Date

    public init(
        scanner: CLILogScanner = CLILogScanner(),
        defaultModel: @escaping @Sendable () -> String? = { CLILogin.defaultModel() },
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.scanner = scanner
        self.readDefaultModel = defaultModel
        self.now = now
    }

    public func refresh() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        let time = now()
        turns = await scanner.scan(now: time)
        defaultModel = readDefaultModel()
    }

    /// Per-model totals for the selected span, most expensive first.
    public var models: [ModelUsage] {
        let start = span.start(from: now())
        return ModelUsage.summarize(turns.lazy.filter { $0.at >= start })
    }

    public var total: Double { models.reduce(0) { $0 + $1.cost } }

    /// When the CLI last answered, to explain an empty or old breakdown.
    public var lastTurn: Date? { turns.last?.at }
}

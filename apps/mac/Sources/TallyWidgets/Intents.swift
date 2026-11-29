import AppIntents
import Foundation
import TallyWidgetModel

// The widgets' configuration intents and the "Open Tally" action. Accounts come from widget.json,
// so the picker lists what the app last wrote.

/// What the small widget shows.
enum UsageMetric: String, AppEnum {
    case fiveHour, weekly, monthly, spendToday, nextCap

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    static let caseDisplayRepresentations: [UsageMetric: DisplayRepresentation] = [
        .fiveHour: "5 hour",
        .weekly: "Weekly",
        .monthly: "Monthly",
        .spendToday: "Spend today",
        .nextCap: "Next cap",
    ]
}

/// The window an accounts list ranks and draws.
enum WindowChoice: String, AppEnum {
    case fiveHour, weekly

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Window"
    static let caseDisplayRepresentations: [WindowChoice: DisplayRepresentation] = [
        .fiveHour: "5 hour",
        .weekly: "Weekly",
    ]

    var metric: WidgetData.WindowMetric { self == .fiveHour ? .fiveHour : .weekly }
    var title: String { self == .fiveHour ? "5 hour" : "Weekly" }
}

struct AccountEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Account"
    static let defaultQuery = AccountQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct AccountQuery: EntityQuery {
    private func all() -> [AccountEntity] {
        (WidgetFile.load()?.accounts ?? []).map { AccountEntity(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [AccountEntity.ID]) async throws -> [AccountEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [AccountEntity] { all() }

    /// The menu bar account, so a new widget shows what the menu bar does.
    func defaultResult() async -> AccountEntity? {
        let data = WidgetFile.load()
        let entities = all()
        return entities.first { $0.id == data?.focused } ?? entities.first
    }
}

/// Small: one account's metric, today's spend, or the next cap. Next cap and Spend today look
/// across all accounts, so they hide the Account picker.
struct UsageIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Usage"
    static let description = IntentDescription("One account's 5 hour, weekly or monthly use, today's spend, or the next cap.")

    @Parameter(title: "Account")
    var account: AccountEntity?

    @Parameter(title: "Metric", default: .fiveHour)
    var metric: UsageMetric

    static var parameterSummary: some ParameterSummary {
        When(\.$metric, .oneOf, [.nextCap, .spendToday]) {
            Summary { \.$metric }
        } otherwise: {
            Summary {
                \.$account
                \.$metric
            }
        }
    }
}

/// Medium and large: every account, most urgent first.
struct AccountsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Accounts"
    static let description = IntentDescription("Every account's 5 hour or weekly use, most urgent first.")

    @Parameter(title: "Window", default: .fiveHour)
    var window: WindowChoice
}

/// Medium: one account's three meters and forecasts.
struct AccountIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Account"
    static let description = IntentDescription("One account's 5 hour, weekly and monthly use.")

    @Parameter(title: "Account")
    var account: AccountEntity?
}

/// Opens Tally's usage panel from the menu bar (through `tally://open`).
struct OpenTallyIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Tally"
    static let description = IntentDescription("Opens Tally's usage panel.")

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(WidgetFile.openURL))
    }
}

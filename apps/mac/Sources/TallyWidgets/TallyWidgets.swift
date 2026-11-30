import AppIntents
import SwiftUI
import WidgetKit

/// Tally's widget extension (`Tally.app/Contents/PlugIns/TallyWidgets.appex`). It reads only
/// `widget.json` from the app group; clicking any widget opens Tally's panel.
@main
struct TallyWidgets: WidgetBundle {
    var body: some Widget {
        UsageWidget()
        AccountsWidget()
        AccountWidget()
    }
}

struct UsageWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TallyUsage", intent: UsageIntent.self, provider: Provider<UsageIntent>()) { entry in
            UsageView(entry: entry).tallyWidget()
        }
        .configurationDisplayName("Usage")
        .description("One account's 5 hour, weekly or monthly use, today's spend, or the next cap.")
        .supportedFamilies([.systemSmall])
    }
}

struct AccountsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TallyAccounts", intent: AccountsIntent.self, provider: Provider<AccountsIntent>()) { entry in
            AccountsView(entry: entry).tallyWidget()
        }
        .configurationDisplayName("Accounts")
        .description("Every account, most urgent first.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct AccountWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TallyAccount", intent: AccountIntent.self, provider: Provider<AccountIntent>()) { entry in
            AccountView(entry: entry).tallyWidget()
        }
        .configurationDisplayName("Account")
        .description("One account's 5 hour, weekly and monthly use and forecasts.")
        .supportedFamilies([.systemMedium])
    }
}

extension View {
    /// The system widget background, and a click anywhere opens Tally's panel.
    func tallyWidget() -> some View {
        containerBackground(.background, for: .widget)
            .widgetURL(WidgetFile.openURL)
    }
}

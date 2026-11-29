import SwiftUI
import TallyModels
import TallyState

/// "cmd logs on this Mac": spend, turns and cache hits per model or project from the `cmd` CLI's
/// logs, machine-wide (the logs don't record the account). Always the last card in the panel; its
/// header folds it away.
///
/// One table at a time behind a native segmented control. The top three rows show, then a
/// "N more" row carrying the hidden rows' totals, so the visible rows always sum to the header.
struct ModelsSection: View {
    @Bindable var models: ModelUsageStore
    /// The engine isn't answering: values go secondary and the header shows the data's age.
    let stale: Bool
    let now: Date
    @Environment(\.openURL) private var openURL

    private static let top = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !models.isCollapsed {
                Picker("Table", selection: $models.table) {
                    ForEach(ModelUsageStore.Table.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .disabled(!hasRows)
                content
            }
        }
        .padding(12)
        .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
    }

    private var hasRows: Bool { models.logs == .ok && !models.rows.isEmpty }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Button { models.isCollapsed.toggle() } label: {
                HStack(spacing: 8) {
                    IconTile(symbol: "cpu", tint: .secondary, size: 22, font: .system(size: 11, weight: .medium), cornerRadius: 6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("cmd logs on this Mac").font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
                        if stale, let last = models.lastTurn {
                            Label(Format.ago(last, from: now), systemImage: "clock")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .labelStyle(TightLabel())
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .help(models.isCollapsed ? "Show the cmd logs" : "Hide the cmd logs")
            .accessibilityLabel("cmd logs on this Mac")
            .accessibilityValue(models.isCollapsed ? "Collapsed" : "Expanded")
            Spacer(minLength: 2)
            if models.logs == .firstLoad {
                Text("Checking…").font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                spanMenu
            }
        }
    }

    /// "7 days · $5.03": the span first, then what was spent in it.
    private var spanMenu: some View {
        Menu {
            Picker("Span", selection: $models.span) {
                ForEach(ModelUsageStore.Span.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            // One Text: a menu label shows only its first text view.
            (Text(models.span.rawValue + (hasRows ? " · " : "")).foregroundStyle(.secondary)
                + Text(hasRows ? Format.dollars(models.total) : "").fontWeight(.semibold))
                .font(.system(size: 11.5))
                .monospacedDigit()
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Span")
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch models.logs {
        case .firstLoad:
            message("Checking…", "Reading the cmd logs for the first time.")
        case .denied(let path), .blocked(let path):
            accessProblem(path: path, blocked: models.logs == .blocked(path: path))
        case .missing:
            message("No cmd turns yet", "Turns you run with the cmd CLI on this Mac show up here.")
        case .ok:
            if models.rows.isEmpty {
                message("No cmd turns in \(spanWords)", "Turns you run with the cmd CLI on this Mac show up here.")
            } else {
                table
            }
        }
    }

    private var spanWords: String {
        switch models.span {
        case .today: "today"
        case .week: "the last 7 days"
        case .month: "the last 30 days"
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 12, weight: .medium))
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    /// The reason with the path, and a real remedy: Privacy settings when macOS blocks Tally, a
    /// command that gives the folder back to the user when its permissions do.
    private func accessProblem(path: String, blocked: Bool) -> some View {
        let shown = (path as NSString).abbreviatingWithTildeInPath
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "exclamationmark.circle").font(.system(size: 10, weight: .semibold)).foregroundStyle(.orange)
                Text(blocked ? "macOS blocks Tally from reading \(shown)" : "Can't read \(shown): permission denied")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 12))
            HStack(spacing: 6) {
                if blocked {
                    Button("Open Privacy Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { openURL(url) }
                    }
                    .help("Turn on Full Disk Access for Tally")
                } else {
                    CopyButton(title: "Copy fix", help: "Copies a command that gives the folder back to you; run it in Terminal") {
                        Pasteboard.copy("sudo chown -R \"$USER\" '\(path.replacingOccurrences(of: "'", with: "'\\''"))'")
                        return true
                    }
                }
                Button("Reveal in Finder") { openURL(URL(filePath: path).deletingLastPathComponent()) }
                Button("Try again") { models.retry() }
            }
            .controlSize(.small)
        }
    }

    // MARK: Table

    private var table: some View {
        let rows = models.rows
        let total = max(models.total, 0.000_001)
        let shown = models.showsAll ? rows : Array(rows.prefix(Self.top))
        let hidden = rows.dropFirst(shown.count)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Text(models.table == .models ? "Model" : "Project").frame(maxWidth: .infinity, alignment: .leading)
                Text("Spend").frame(width: Column.spend, alignment: .trailing)
                Text("Turns").frame(width: Column.turns, alignment: .trailing)
                Text("Cache hit").frame(width: Column.cache, alignment: .trailing)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            ForEach(shown) { row in
                UsageRowView(row: row, share: row.cost / total, stale: stale)
            }

            if rows.count > Self.top {
                Button { models.showsAll.toggle() } label: {
                    HStack(spacing: 0) {
                        Label(models.showsAll ? "Show less" : "\(hidden.count) more",
                              systemImage: models.showsAll ? "chevron.up" : "chevron.down")
                            .labelStyle(TightLabel())
                            .frame(maxWidth: .infinity, alignment: .leading)
                        // The hidden rows' totals, so what shows adds up to the header.
                        if !models.showsAll {
                            Text(Format.dollars(hidden.reduce(0) { $0 + $1.cost })).frame(width: Column.spend, alignment: .trailing)
                            Text(hidden.reduce(0) { $0 + $1.turns }.formatted()).frame(width: Column.turns, alignment: .trailing)
                            Color.clear.frame(width: Column.cache, height: 1)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    enum Column {
        static let spend: CGFloat = 54
        static let turns: CGFloat = 44
        static let cache: CGFloat = 62
    }
}

/// One model or project: name, spend, turns, cache hit, then its share of the span's spend as a
/// bar across the row. The tooltip adds $/turn and the share in words.
private struct UsageRowView: View {
    let row: ModelUsageStore.Row
    /// Share of the span's spend, 0...1.
    let share: Double
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 0) {
                Text(row.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(Format.dollars(row.cost)).frame(width: ModelsSection.Column.spend, alignment: .trailing)
                Text(row.turns.formatted()).foregroundStyle(.secondary).frame(width: ModelsSection.Column.turns, alignment: .trailing)
                Text(Format.percent(row.cacheHitRate)).foregroundStyle(.secondary).frame(width: ModelsSection.Column.cache, alignment: .trailing)
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(stale ? .secondary : .primary)
            Bar(fraction: share, tint: .secondary.opacity(0.8), height: 2)
        }
        .contentShape(Rectangle())
        .help("\(row.name)\n\(row.turns.formatted()) turns · \(Format.percent(row.cacheHitRate)) cache hit · \(Format.cents(row.costPerTurn)) a turn · \(Format.percent(share)) of spend")
    }
}

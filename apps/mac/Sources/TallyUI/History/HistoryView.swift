import SwiftUI
import TallyState
import UniformTypeIdentifiers

/// What the History window asks of the app: the clipboard and the key flow live outside TallyUI.
public struct HistoryActions {
    public var copy: (String) -> Void
    public var updateKey: () -> Void

    public init(copy: @escaping (String) -> Void, updateKey: @escaping () -> Void) {
        self.copy = copy
        self.updateKey = updateKey
    }
}

/// The History window: readouts, then heat strips for all accounts or a bar chart for one, a
/// table and the plan fit lines. The toolbar holds the account popup, the 7 / 30 / 90 day span,
/// the date range (or Checking… / stale age) and Export.
public struct HistoryView: View {
    @Bindable var store: HistoryStore
    let actions: HistoryActions

    @State private var exporting: CSVDocument?
    @State private var copied = false
    @State private var copies = 0
    @State private var exportFailed = false

    public init(store: HistoryStore, actions: HistoryActions) {
        self.store = store
        self.actions = actions
    }

    public var body: some View {
        let now = Date()
        let days = store.calendar(now: now)
        let accounts = store.scoped
        content(days: days, accounts: accounts, now: now)
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(width: 808, alignment: .topLeading)
            .foregroundStyle(store.isStale ? .secondary : .primary)
            .toolbar { toolbar(days: days, now: now) }
            .task { store.reload() }
            .onChange(of: store.engine.snapshot?.lastRefresh) { store.reload() }
            .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                          document: exporting, contentType: .commaSeparatedText,
                          defaultFilename: exporting?.name) { result in
                if case .failure(let error) = result { store.noteSaveFailed(error) }
            }
    }

    // MARK: Content

    @ViewBuilder
    private func content(days: [HistoryDay], accounts: [HistoryAccount], now: Date) -> some View {
        let hasRows = accounts.contains { a in days.contains { store.days(of: a.id)[$0.key] != nil } }
        VStack(alignment: .leading, spacing: 18) {
            if store.accounts.isEmpty {
                empty(title: store.loaded == nil ? "Checking…" : "No accounts yet", detail: nil, account: nil)
            } else if store.loaded == nil {
                empty(title: "Checking…", detail: nil, account: nil)
            } else if !hasRows {
                let one = store.scope == nil ? nil : accounts.first
                empty(title: "No usage\(one.map { " on \($0.label)" } ?? "") in these \(days.count) days",
                      detail: one?.isRevoked == true ? "Its key was revoked. History up to then stays here." : nil,
                      account: one)
            } else {
                readouts(days: days, accounts: accounts)
                if store.scope == nil {
                    HeatStrips(accounts: accounts, days: days, usage: store.days(of:))
                    AccountTable(accounts: accounts, days: days, usage: store.days(of:))
                } else if let account = accounts.first {
                    if account.isRevoked { revokedNote(account) }
                    PeakChart(account: account, days: days, rows: store.days(of: account.id), now: now)
                    DailyTable(days: days, rows: store.days(of: account.id),
                               periodStart: account.renewsAt.flatMap { Calendar.current.date(byAdding: .month, value: -1, to: $0) })
                }
                PlanFitLines(accounts: accounts, single: store.scope != nil)
            }
        }
    }

    private func readouts(days: [HistoryDay], accounts: [HistoryAccount]) -> some View {
        let rows = accounts.flatMap { a in days.compactMap { store.days(of: a.id)[$0.key] } }
        let hits = rows.reduce(0) { $0 + $1.capHits }
        return HStack(alignment: .top, spacing: 40) {
            HistoryReadout(caption: "spent") { Text(HistoryFormat.usd(rows.reduce(0) { $0 + $1.cost })) }
            HistoryReadout(caption: "5 hour cap hits") {
                HStack(spacing: 4) {
                    if hits > 0 { Image(systemName: "bolt.fill").font(.system(size: 18, weight: .semibold)) }
                    Text("\(hits)")
                }
                .foregroundStyle(hits > 0 && !store.isStale ? AnyShapeStyle(.red) : AnyShapeStyle(.foreground))
            }
            HistoryReadout(caption: "peak 5 hour") { Text(HistoryFormat.percent(rows.map(\.peakFive).max() ?? 0)) }
            HistoryReadout(caption: "peak weekly") { Text(HistoryFormat.percent(rows.map(\.peakWeek).max() ?? 0)) }
        }
    }

    private func revokedNote(_ account: HistoryAccount) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "nosign").foregroundStyle(.red)
            Text("\(account.label)'s key was revoked. Its history up to then stays here.")
                .font(.system(size: 12))
            Spacer()
            Button("Update key…", action: actions.updateKey).controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .insetCard(fill: 0.35, cornerRadius: 8)
    }

    /// No rows: nothing in the span, no accounts, or the first load still out.
    private func empty(title: String, detail: String?, account: HistoryAccount?) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .medium))
            if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
            HStack(spacing: 8) {
                if let wider = HistoryStore.Span.allCases.first(where: { $0.rawValue > store.span.rawValue }), store.loaded != nil, !store.accounts.isEmpty {
                    Button("Show \(wider.title)") { store.span = wider }
                }
                if account?.isRevoked == true { Button("Update key…", action: actions.updateKey) }
            }
            .controlSize(.small)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 140)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbar(days: [HistoryDay], now: Date) -> some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            // The window title is hidden so the title can lead the controls, as in the design.
            Text("Usage history").font(.system(size: 13, weight: .semibold)).fixedSize().padding(.horizontal, 6)
            Picker("Account", selection: $store.scope) {
                Text("All accounts").tag(UUID?.none)
                Divider()
                ForEach(store.accounts) { account in
                    Text(account.label).tag(UUID?.some(account.id))
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Account")
            Picker("Span", selection: $store.span) {
                ForEach(HistoryStore.Span.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Days to show")
        }
        // Pushes the date range and Export to the trailing edge (macOS 26; earlier they follow the span).
        if #available(macOS 26, *) { ToolbarSpacer(.flexible) }
        ToolbarItemGroup(placement: .primaryAction) {
            status(days: days, now: now)
            exportMenu
        }
    }

    /// Checking… while a load is out, the data's age when it's stale, else the date range.
    @ViewBuilder
    private func status(days: [HistoryDay], now: Date) -> some View {
        Group {
            if exportFailed {
                Label("Couldn't export", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if store.isLoading {
                Text("Checking…")
            } else if store.failure != nil {
                Label("Couldn't load history", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if store.isStale {
                Label(store.lastRefresh.map { HistoryFormat.ago($0, now: now) } ?? "Not up to date", systemImage: "clock")
            } else {
                Text(HistoryFormat.range(days))
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .fixedSize()
    }

    private var exportMenu: some View {
        Menu {
            Button("Daily CSV…") { Task { await saveCSV(.daily) } }
            Button("cmd turns CSV…") { Task { await saveCSV(.turns) } }
            Divider()
            Button("Copy summary") { Task { await copySummary() } }
                .keyboardShortcut("c", modifiers: [.command, .shift])
        } label: {
            if copied {
                Label("Copied", systemImage: "checkmark")
            } else {
                Label("Export", systemImage: "square.and.arrow.up")
            }
        }
        .labelStyle(.titleAndIcon)
        .fixedSize()
        .help("Export")
    }

    private func saveCSV(_ format: HistoryStore.ExportFormat) async {
        guard let text = await store.export(format) else { return flagExportFailure() }
        let kind = format == .turns ? "cmd-turns" : "daily"
        exporting = CSVDocument(text: text, name: "tally-\(kind)-\(store.span.rawValue)d.csv")
    }

    private func copySummary() async {
        guard let text = await store.export(.summary) else { return flagExportFailure() }
        actions.copy(text)
        copies += 1
        let copy = copies
        copied = true
        try? await Task.sleep(for: .seconds(2))
        // A later copy owns the "Copied" label until its own two seconds are up.
        if copy == copies { copied = false }
    }

    private func flagExportFailure() {
        exportFailed = true
        Task {
            try? await Task.sleep(for: .seconds(3))
            exportFailed = false
        }
    }
}

/// An engine export as a file for the save panel.
struct CSVDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]
    let text: String
    let name: String

    init(text: String, name: String) {
        self.text = text
        self.name = name
    }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
        name = configuration.file.filename ?? "tally.csv"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

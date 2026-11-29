import Foundation

/// `widget.json`: what the app hands the widget extension through the app group container. The
/// extension is sandboxed and never talks to the engine, so this holds every value the widgets
/// draw, already computed by the engine. No keys, no key hints.
public struct WidgetData: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable {
        /// The engine is connected (or reconnecting with its last snapshot).
        case live
        /// Connected, but nothing has been read yet.
        case checking
        /// Tally quit, or its engine can't start.
        case notRunning
        case noAccounts
    }

    /// When the app wrote this file. The app rewrites it at least every 30 minutes while it runs,
    /// so an old stamp means Tally isn't running.
    public var writtenAt: Date
    public var status: Status
    /// The engine dropped and the values are its last snapshot.
    public var stale: Bool
    /// When the engine last refreshed.
    public var lastData: Date?
    /// Enabled accounts, in the user's order.
    public var accounts: [Account]
    /// The menu bar account, for widgets with no account picked.
    public var focused: String?
    /// The account whose 5 hour window caps soonest, or with none capping the highest 5 hour use.
    public var nextCap: String?
    /// Spent today across enabled accounts.
    public var today: Double?

    public init(writtenAt: Date, status: Status, stale: Bool = false, lastData: Date? = nil, accounts: [Account] = [],
                focused: String? = nil, nextCap: String? = nil, today: Double? = nil) {
        self.writtenAt = writtenAt
        self.status = status
        self.stale = stale
        self.lastData = lastData
        self.accounts = accounts
        self.focused = focused
        self.nextCap = nextCap
        self.today = today
    }

    public struct Window: Codable, Hashable, Sendable {
        public var percent: Int
        public var fraction: Double
        public var resetsAt: Date?
        /// When the engine's forecast says this window caps before it resets.
        public var capAt: Date?

        public init(percent: Int, fraction: Double, resetsAt: Date?, capAt: Date?) {
            self.percent = percent
            self.fraction = fraction
            self.resetsAt = resetsAt
            self.capAt = capAt
        }

        public var atCap: Bool { fraction >= 1 }
        public var willCap: Bool { !atCap && capAt != nil }
    }

    public struct Monthly: Codable, Hashable, Sendable {
        /// Credits used this month, USD.
        public var used: Double
        public var remaining: Double
        /// Used share of the grant, when the grant is known.
        public var fraction: Double?
        /// When credits run out at the recent spend rate.
        public var runsOutAt: Date?
        public var renewsAt: Date?

        public init(used: Double, remaining: Double, fraction: Double?, runsOutAt: Date?, renewsAt: Date?) {
            self.used = used
            self.remaining = remaining
            self.fraction = fraction
            self.runsOutAt = runsOutAt
            self.renewsAt = renewsAt
        }

        /// Credits run out before the plan renews.
        public var willRunOut: Bool {
            guard let runsOutAt else { return false }
            return renewsAt.map { runsOutAt < $0 } ?? true
        }
    }

    public enum State: String, Codable, Sendable {
        case ready
        /// Not read yet.
        case checking
        /// The last good reading, kept while refreshes fail.
        case stale
        /// No reading and the last refresh failed.
        case failing
        case revoked
    }

    public struct Account: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var state: State
        public var fiveHour: Window?
        public var weekly: Window?
        public var monthly: Monthly?
        public var today: Double?
        public var period: Double?
        public var fetchedAt: Date?

        public init(id: String, name: String, state: State, fiveHour: Window? = nil, weekly: Window? = nil,
                    monthly: Monthly? = nil, today: Double? = nil, period: Double? = nil, fetchedAt: Date? = nil) {
            self.id = id
            self.name = name
            self.state = state
            self.fiveHour = fiveHour
            self.weekly = weekly
            self.monthly = monthly
            self.today = today
            self.period = period
            self.fetchedAt = fetchedAt
        }

        public func window(_ metric: WindowMetric) -> Window? {
            metric == .fiveHour ? fiveHour : weekly
        }
    }

    public enum WindowMetric: String, Codable, Sendable {
        case fiveHour, weekly
    }

    public func account(_ id: String?) -> Account? {
        id.flatMap { id in accounts.first { $0.id == id } }
    }

    /// Accounts most urgent first for a window: at the cap, then capping soonest, then the highest
    /// use; accounts with no reading (revoked, failing, checking) go last in their own order.
    public func rows(_ metric: WindowMetric) -> [Account] {
        func rank(_ a: Account) -> (Int, Double) {
            guard let w = a.window(metric) else { return (3, 0) }
            if w.atCap { return (0, 0) }
            if let capAt = w.capAt { return (1, capAt.timeIntervalSince1970) }
            return (2, -w.fraction)
        }
        return accounts.enumerated().sorted { l, r in
            let a = rank(l.element), b = rank(r.element)
            return a != b ? a < b : l.offset < r.offset
        }.map(\.element)
    }

    /// The same data without the timestamps that change on every refresh, to decide whether the
    /// widgets need a reload.
    public var content: WidgetData {
        var copy = self
        copy.writtenAt = .distantPast
        copy.lastData = nil
        copy.accounts = accounts.map { a in
            var a = a
            a.fetchedAt = nil
            return a
        }
        return copy
    }
}

// MARK: File

extension WidgetData {
    public static let fileName = "widget.json"

    /// `widget.json` in the app group container, or nil when the group is unknown (`swift run`).
    public static func url(group: String?) -> URL? {
        guard let group, !group.isEmpty,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return dir.appending(path: fileName)
    }

    /// The app group id `build.sh` stamps into the app's and the extension's Info.plist.
    public static var bundleGroup: String? {
        Bundle.main.object(forInfoDictionaryKey: "TallyAppGroup") as? String
    }

    public static func decode(_ data: Data) throws -> WidgetData {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(WidgetData.self, from: data)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

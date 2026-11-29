import Foundation

// Codable mirrors of `packages/contracts` (TypeScript, Effect Schema), the single source of truth.
// `swift test` decodes the fixtures the server tests write (`packages/contracts/fixtures`), so a
// contract change this file doesn't follow fails CI. Times are epoch milliseconds.

public let protocolVersion = 1

public func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

public struct WireProblem: Codable, Hashable, Sendable {
    /// revoked, secretStore, offline, server, unreadable
    public let kind: String
    public let status: Int?

    public init(kind: String, status: Int?) {
        self.kind = kind
        self.status = status
    }
}

public struct WireWindow: Codable, Hashable, Sendable {
    public let used: Double
    public let cap: Double
    public let percent: Double
    public let fraction: Double
    public let resetsAt: Double?
}

/// A `{"_tag": ...}` union member's tag, for decoding tagged unions.
private struct Tag: Decodable { let _tag: String }

public enum WirePace: Decodable, Hashable, Sendable {
    case capAt(Double)
    case resetsFirst
    case idle

    private struct CapAt: Decodable { let at: Double }

    public init(from decoder: any Decoder) throws {
        switch try Tag(from: decoder)._tag {
        case "CapAt": self = .capAt(try CapAt(from: decoder).at)
        case "ResetsFirst": self = .resetsFirst
        default: self = .idle
        }
    }
}

public enum WireAccountState: Decodable, Hashable, Sendable {
    case unread
    case ready
    case stale(WireProblem)
    case failed(WireProblem)
    case disabled

    private struct WithProblem: Decodable { let problem: WireProblem }

    public init(from decoder: any Decoder) throws {
        switch try Tag(from: decoder)._tag {
        case "Ready": self = .ready
        case "Stale": self = .stale(try WithProblem(from: decoder).problem)
        case "Failed": self = .failed(try WithProblem(from: decoder).problem)
        case "Disabled": self = .disabled
        default: self = .unread
        }
    }
}

public enum WirePlanFit: Decodable, Hashable, Sendable {
    case tight(capHits: Int)
    case roomy(peakWeekly: Double, cheaper: String?)
    case fits(peakWeekly: Double)

    private struct Tight: Decodable { let capHits: Int }
    private struct Roomy: Decodable { let peakWeekly: Double; let cheaper: String? }
    private struct Fits: Decodable { let peakWeekly: Double }

    public init(from decoder: any Decoder) throws {
        switch try Tag(from: decoder)._tag {
        case "Tight": self = .tight(capHits: try Tight(from: decoder).capHits)
        case "Roomy":
            let r = try Roomy(from: decoder)
            self = .roomy(peakWeekly: r.peakWeekly, cheaper: r.cheaper)
        default: self = .fits(peakWeekly: try Fits(from: decoder).peakWeekly)
        }
    }
}

public struct WireDay: Codable, Hashable, Sendable {
    public let account: String
    public let day: String
    public let cost: Double
    public let requests: Double
    public let peakFive: Double
    public let peakWeek: Double
    public let capHits: Int
}

public struct WirePlan: Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let monthlyCredits: Double?
    public let renewsAt: Double?
    public let free: Bool
}

public struct WireSpend: Codable, Hashable, Sendable {
    public let cost: Double
    public let tokensIn: Double
    public let tokensOut: Double
    public let requests: Double
}

public struct WireSpendPair: Codable, Hashable, Sendable {
    public let period: WireSpend?
    public let today: WireSpend?
}

public struct WireAccount: Decodable, Hashable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let enabled: Bool
    public let keyHint: String
    public let state: WireAccountState
    public let fiveHour: WireWindow?
    public let weekly: WireWindow?
    public let monthly: WireWindow?
    public let monthlyRemaining: Double?
    public let fetchedAt: Double?
    public let plan: WirePlan?
    public let spend: WireSpendPair
    public let spark: [Double]
    public let pace: WirePace?
    /// Change in 5 hour use over the last hour, in percentage points.
    public let fiveHourTrend: Double?
    public let weeklyPace: WirePace?
    public let monthlyRunsOutAt: Double?
    public let planFit: WirePlanFit?
    public let studioUrl: String?
    public let checking: Bool
}

public struct WireUsageRow: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let provider: String?
    public let cost: Double
    public let tokens: Double
    public let turns: Double
    public let cacheHitRate: Double
    public let costPerTurn: Double
}

public struct WireBreakdown: Codable, Hashable, Sendable {
    public let today: [WireUsageRow]
    public let week: [WireUsageRow]
    public let month: [WireUsageRow]
}

public enum WireMenuBar: Decodable, Hashable, Sendable {
    case idle
    case revoked(account: String)
    /// `metric` is "fiveHour" or "weekly"; `showText` is false for the ring-only style;
    /// `forecast` is "calm", "willCap" or "atCap"; `freshness` is "live", "stale" or "offline".
    case window(account: String, window: WireWindow, metric: String, showText: Bool, forecast: String, freshness: String)

    private struct Revoked: Decodable { let account: String }
    private struct Window: Decodable {
        let account: String; let window: WireWindow; let metric: String; let showText: Bool; let forecast: String; let freshness: String
    }

    public init(from decoder: any Decoder) throws {
        switch try Tag(from: decoder)._tag {
        case "Revoked": self = .revoked(account: try Revoked(from: decoder).account)
        case "Window":
            let w = try Window(from: decoder)
            self = .window(account: w.account, window: w.window, metric: w.metric, showText: w.showText, forecast: w.forecast, freshness: w.freshness)
        default: self = .idle
        }
    }
}

public struct WireSettings: Codable, Hashable, Sendable {
    public let refreshMinutes: Int
    public let logLevel: String
    /// focused, ring, nextCap, weekly
    public let labelStyle: String
    /// off, willCap, threshold
    public let alertMode: String
    /// 5 hour percent for the `threshold` mode.
    public let alertAt: Int
    public let alertRevoked: Bool
}

public struct WireToday: Codable, Hashable, Sendable {
    public let cost: Double
    public let counted: Int
    public let of: Int
}

public struct WireCmdLogin: Codable, Hashable, Sendable {
    public let available: Bool
    public let keyHint: String?
}

/// Whether the `cmd` session logs at `path` can be read: ok, missing, denied (file permissions)
/// or blocked (OS privacy settings).
public struct WireCmdLogs: Codable, Hashable, Sendable {
    public let state: String
    public let path: String
}

public struct Snapshot: Decodable, Hashable, Sendable {
    public let `protocol`: Int
    public let version: String
    public let takenAt: Double
    public let lastRefresh: Double?
    public let refreshing: Bool
    public let accounts: [WireAccount]
    public let focused: String?
    public let roomiest: String?
    /// The account "Next cap" follows, whatever the label style.
    public let nextCap: String?
    public let menuBar: WireMenuBar
    public let today: WireToday?
    public let models: WireBreakdown
    public let projects: WireBreakdown
    public let lastTurn: Double?
    public let cmdLogs: WireCmdLogs
    public let defaultModel: String?
    public let settings: WireSettings
    public let cmdLogin: WireCmdLogin
}

public struct EngineInfo: Codable, Hashable, Sendable {
    public let `protocol`: Int
    public let version: String
    public let channel: String
    public let mode: String
    public let pid: Int
    public let port: Int
    public let startedAt: Double
    public let dataDir: String
}

/// `<data dir>/engine.json`: how to reach a running engine.
public struct EngineFile: Codable, Hashable, Sendable {
    public let pid: Int32
    public let port: Int
    public let token: String
    public let `protocol`: Int
    public let version: String
    public let mode: String
    public let startedAt: Double
}

/// `engine.doctor`, the subset the app shows and copies. Encodable so "Copy diagnostics" can
/// paste it; it holds key hints, never keys.
public struct DoctorReport: Codable, Sendable {
    public struct Account: Codable, Sendable {
        public let label: String
        public let keyHint: String
        public let enabled: Bool
        public let state: String
        public let lastSuccessAt: Double?
        public let secretReadable: Bool
    }
    public struct Paths: Codable, Sendable {
        public let data: String
        public let database: String
        public let logs: String
    }
    public struct Recent: Codable, Sendable {
        public let t: String
        public let src: String
        public let msg: String
    }
    /// Total size of the log files, and the oldest one's last write.
    public struct Logs: Codable, Sendable {
        public let bytes: Double
        public let since: Double?
    }
    /// Where `tally` is installed, and the binary an install would link (nil from source).
    public struct Cli: Codable, Sendable {
        public let installedAt: String?
        public let binary: String?
    }
    public let info: EngineInfo
    public let uptimeMs: Double
    public let logs: Logs
    public let cli: Cli
    public let paths: Paths
    public let accounts: [Account]
    public let recentErrors: [Recent]
}

public enum EngineEvent: Decodable, Hashable, Sendable {
    case refreshFailed(account: String, problem: WireProblem)
    case keyRevoked(account: String)
    /// Only sent for alerts the settings turn on. `kind` is "threshold" or "revoked".
    case alert(account: String, label: String, kind: String, percent: Int?, resetsAt: Double?)
    case other(String)

    private struct Failed: Decodable { let account: String; let problem: WireProblem }
    private struct Revoked: Decodable { let account: String }
    private struct Alert: Decodable { let account: String; let label: String; let kind: String; let percent: Int?; let resetsAt: Double? }

    public init(from decoder: any Decoder) throws {
        switch try Tag(from: decoder)._tag {
        case "RefreshFailed":
            let f = try Failed(from: decoder)
            self = .refreshFailed(account: f.account, problem: f.problem)
        case "KeyRevoked": self = .keyRevoked(account: try Revoked(from: decoder).account)
        case "AlertFired":
            let a = try Alert(from: decoder)
            self = .alert(account: a.account, label: a.label, kind: a.kind, percent: a.percent, resetsAt: a.resetsAt)
        case let tag: self = .other(tag)
        }
    }
}

/// `cli.install`'s answer: the link it made.
public struct CliInstalled: Decodable, Sendable {
    public let path: String
}

/// Why `cli.install` failed, with the shell line that does it by hand (nil when there is none).
public struct CliInstallFailure: Decodable, Sendable, Hashable {
    public let message: String
    public let dir: String
    public let command: String?

    public init(message: String, dir: String, command: String?) {
        self.message = message
        self.dir = dir
        self.command = command
    }
}

/// What `accounts.probe` says about a key before it's saved.
public struct Probe: Decodable, Sendable {
    public let keyHint: String
    public let plan: WirePlan?
    public let suggestedLabel: String
    public let duplicateOf: String?
}

public struct LegacySample: Encodable, Sendable {
    public let at: Double
    public let used: Double
    public let cap: Double
    public let resetsAt: Double?
    public init(at: Double, used: Double, cap: Double, resetsAt: Double?) {
        self.at = at
        self.used = used
        self.cap = cap
        self.resetsAt = resetsAt
    }
}

public struct LegacyAccount: Encodable, Sendable {
    public let id: String
    public let label: String
    public let enabled: Bool
    public let key: String
    public init(id: String, label: String, enabled: Bool, key: String) {
        self.id = id
        self.label = label
        self.enabled = enabled
        self.key = key
    }
}

public struct ImportResult: Decodable, Sendable {
    public let imported: Int
    public let skipped: Int
}

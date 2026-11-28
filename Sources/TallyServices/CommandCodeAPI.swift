import Foundation
import TallyModels

/// Reads usage for one API key. `CommandCodeAPI` is the live implementation; tests pass fakes.
public protocol UsageFetching: Sendable {
    func usage(key: String) async throws(FetchError) -> Usage
    /// Nil means the account has no subscription (free tier).
    func subscription(key: String) async throws(FetchError) -> Subscription?
}

/// Command Code's billing API, the same undocumented `/alpha` routes the `cmd` CLI calls with its key.
/// There is no public contract, so decoding is lenient: optional parts that drift are dropped,
/// and only a missing core field fails the read.
public struct CommandCodeAPI: UsageFetching {
    private let session: URLSession
    private let base: URL

    public init(session: URLSession = .shared, base: URL = URL(string: "https://api.commandcode.ai")!) {
        self.session = session
        self.base = base
    }

    public func usage(key: String) async throws(FetchError) -> Usage {
        try Self.decodeUsage(await get("alpha/billing/credits", key: key), fetchedAt: Date())
    }

    public func subscription(key: String) async throws(FetchError) -> Subscription? {
        try Self.decodeSubscription(await get("alpha/billing/subscriptions", key: key))
    }

    private func get(_ path: String, key: String) async throws(FetchError) -> Data {
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: 15)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw .offline
        }
        guard let http = response as? HTTPURLResponse else { throw .unreadable }
        if let error = Self.error(forStatus: http.statusCode) { throw error }
        return data
    }

    static func error(forStatus status: Int) -> FetchError? {
        switch status {
        case 200..<300: nil
        case 401, 403: .revoked
        default: .server(status)
        }
    }

    // MARK: Decoding

    static func decodeUsage(_ data: Data, fetchedAt: Date) throws(FetchError) -> Usage {
        guard let body = try? JSONDecoder().decode(CreditsBody.self, from: data) else { throw .unreadable }
        let limits = body.windowLimits ?? body.credits.windowLimits
        return Usage(
            fiveHour: limits?.fiveHour?.window,
            weekly: limits?.weekly?.window,
            monthlyRemaining: body.credits.monthlyCredits.value,
            monthlyGranted: body.credits.monthlyCreditsGranted?.value,
            purchased: body.credits.purchasedCredits?.value ?? 0,
            fetchedAt: fetchedAt
        )
    }

    static func decodeSubscription(_ data: Data) throws(FetchError) -> Subscription? {
        guard let body = try? JSONDecoder().decode(SubscriptionBody.self, from: data), body.success else {
            throw .unreadable
        }
        // Only an explicit `"data": null` on success means free tier.
        return body.data.map { Subscription(planID: $0.planId, status: $0.status ?? "unknown", periodEnd: $0.currentPeriodEnd?.date) }
    }
}

// MARK: Wire format

private struct CreditsBody: Decodable {
    struct Credits: Decodable {
        let monthlyCredits: LenientNumber
        let monthlyCreditsGranted: LenientNumber?
        let purchasedCredits: LenientNumber?
        let windowLimits: WindowLimits?

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            monthlyCredits = try c.decode(LenientNumber.self, forKey: .monthlyCredits)
            monthlyCreditsGranted = try? c.decodeIfPresent(LenientNumber.self, forKey: .monthlyCreditsGranted)
            purchasedCredits = try? c.decodeIfPresent(LenientNumber.self, forKey: .purchasedCredits)
            windowLimits = try? c.decodeIfPresent(WindowLimits.self, forKey: .windowLimits)
        }

        enum CodingKeys: String, CodingKey { case monthlyCredits, monthlyCreditsGranted, purchasedCredits, windowLimits }
    }

    let credits: Credits
    let windowLimits: WindowLimits?

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        credits = try c.decode(Credits.self, forKey: .credits)
        windowLimits = try? c.decodeIfPresent(WindowLimits.self, forKey: .windowLimits)
    }

    enum CodingKeys: String, CodingKey { case credits, windowLimits }
}

/// A limit that fails to decode becomes nil rather than failing the whole response.
private struct WindowLimits: Decodable {
    let fiveHour: Limit?
    let weekly: Limit?

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = try? c.decodeIfPresent(Limit.self, forKey: .fiveHour)
        weekly = try? c.decodeIfPresent(Limit.self, forKey: .weekly)
    }

    enum CodingKeys: String, CodingKey { case fiveHour, weekly }
}

private struct Limit: Decodable {
    let used: LenientNumber?
    let cap: LenientNumber
    let resetAt: LenientDate?

    /// Nil for a zero cap, which would make every percentage meaningless.
    var window: UsageWindow? {
        guard cap.value > 0 else { return nil }
        return UsageWindow(used: used?.value ?? 0, cap: cap.value, resetsAt: resetAt?.date)
    }
}

private struct SubscriptionBody: Decodable {
    struct Payload: Decodable {
        let planId: String
        let status: String?
        let currentPeriodEnd: LenientDate?
    }

    let success: Bool
    let data: Payload?
}

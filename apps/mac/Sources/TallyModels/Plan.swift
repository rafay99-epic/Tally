/// A Command Code subscription plan. `monthlyCredits` sizes the monthly bar when the credits
/// endpoint leaves out `monthlyCreditsGranted`.
public struct Plan: Hashable, Sendable {
    public let id: String
    public let name: String
    public let monthlyCredits: Double?

    public init(id: String, name: String, monthlyCredits: Double?) {
        self.id = id
        self.name = name
        self.monthlyCredits = monthlyCredits
    }

    /// Known plans by id, from commandcode.ai/pricing (same table CodexBar keeps).
    public static let catalog: [String: Plan] = Dictionary(
        uniqueKeysWithValues: [
            Plan(id: "individual-go", name: "Go", monthlyCredits: 10),
            Plan(id: "individual-go-v1", name: "Go", monthlyCredits: 10),
            Plan(id: "individual-pro", name: "Pro", monthlyCredits: 30),
            Plan(id: "individual-pro-v1", name: "Pro", monthlyCredits: 80),
            Plan(id: "individual-goat", name: "GOAT", monthlyCredits: 70),
            Plan(id: "individual-max", name: "Max", monthlyCredits: 150),
            Plan(id: "individual-ultra", name: "Ultra", monthlyCredits: 300),
        ].map { ($0.id, $0) }
    )

    /// What an account without a subscription is on.
    public static let free = Plan(id: "free", name: "Free", monthlyCredits: nil)
}

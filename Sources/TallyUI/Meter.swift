import SwiftUI
import TallyModels

/// One labelled bar: `5 hour  ▇▇▇▁▁  42% · 2h 10m`. Without a window it shows only the value.
struct Meter: View {
    let label: String
    let window: UsageWindow?
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Style.track)
                    if let window {
                        Capsule()
                            .fill(Style.fill(for: window.fraction))
                            .frame(width: proxy.size.width * window.fraction)
                    }
                }
            }
            .frame(height: 5)
            Text(value)
                .monospacedDigit()
                .frame(width: 92, alignment: .trailing)
        }
        .font(.system(size: 11.5))
    }
}

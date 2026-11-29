import SwiftUI

/// Vitals' line-and-fill sparkline, drawn with `Path` (no Swift Charts) so it is cheap to redraw.
/// Values are plotted against a fixed 0...1 range, so 40% always sits at the same height.
struct Sparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        ZStack {
            SparklinePath(values: values, closed: true)
                .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            SparklinePath(values: values, closed: false)
                .stroke(tint.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct SparklinePath: Shape {
    let values: [Double]
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count >= 2 else { return path }
        let stepX = rect.width / CGFloat(values.count - 1)
        let points = values.enumerated().map { index, value in
            CGPoint(x: CGFloat(index) * stepX, y: rect.height - CGFloat(min(max(value, 0), 1)) * rect.height)
        }
        if closed {
            path.move(to: CGPoint(x: 0, y: rect.height))
            path.addLines(points)
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.closeSubpath()
        } else {
            path.addLines(points)
        }
        return path
    }
}

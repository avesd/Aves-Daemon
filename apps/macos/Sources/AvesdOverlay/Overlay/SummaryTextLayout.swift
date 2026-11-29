import SwiftUI

enum SummaryTextAnchor: Hashable { case joint, time, end }

struct SummaryTextPositions: PreferenceKey {
    static let space = "overlay-summary"
    static let defaultValue: [SummaryTextAnchor: CGFloat] = [:]
    static func reduce(value: inout [SummaryTextAnchor: CGFloat], nextValue: () -> [SummaryTextAnchor: CGFloat]) {
        value.merge(nextValue()) { _, next in next }
    }
}

extension View {
    func summaryTextAnchor(_ anchor: SummaryTextAnchor, enabled: Bool) -> some View {
        background {
            if enabled {
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .named(SummaryTextPositions.space))
                    let x = (anchor == .end ? frame.maxX : frame.midX) - OverlayLayout.markSize / 2
                    Color.clear.preference(key: SummaryTextPositions.self, value: [anchor: x])
                }
            }
        }
    }
}

struct SummaryTextMask: ViewModifier {
    let mask: CGRect?

    func body(content: Content) -> some View {
        if let mask {
            content.mask { maskView(mask) }
        } else {
            content
        }
    }

    private func maskView(_ mask: CGRect) -> some View {
        Canvas { context, size in
            let start = OverlayLayout.markSize / 2 + OverlayLayout.summarySpacing
            let left = max(0, mask.minX - start), right = min(size.width, mask.maxX - start)
            let top = max(0, size.height / 2 + mask.minY), bottom = min(size.height, size.height / 2 + mask.maxY)
            guard right > left, bottom > top else { return }
            let path = Path(CGRect(x: left, y: top, width: right-left, height: bottom-top))
            let edge: CGPoint, inside: CGPoint
            if left > 0 {
                edge = CGPoint(x: left, y: top); inside = CGPoint(x: left + 2, y: top)
            } else if right < size.width {
                edge = CGPoint(x: right, y: top); inside = CGPoint(x: right - 2, y: top)
            } else if top > 0 {
                edge = CGPoint(x: left, y: top); inside = CGPoint(x: left, y: top + 1.5)
            } else if bottom < size.height {
                edge = CGPoint(x: left, y: bottom); inside = CGPoint(x: left, y: bottom - 1.5)
            } else {
                context.fill(path, with: .color(.white))
                return
            }
            context.fill(path, with: .linearGradient(Gradient(colors: [.clear, .white]), startPoint: edge, endPoint: inside))
        }
    }
}

import SwiftUI

enum Metrics {
    static let width: CGFloat = 432
    static let outer: CGFloat = 8
    static let rowRadius: CGFloat = 6
    static let iconSize: CGFloat = 28
    static let appIconSize: CGFloat = 46
    static let appIconRadius: CGFloat = 11
    static let columnGap: CGFloat = 12
    static let small: CGFloat = 11
    static let mono: CGFloat = 10.5
    static let nestIndent: CGFloat = 12
}

struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: Metrics.small, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Metrics.outer)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

struct StatusLabel: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
        }
        .font(.system(size: Metrics.small))
        .foregroundStyle(.secondary)
    }
}

struct Chevron: View {
    let expanded: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
            .rotationEffect(.degrees(expanded ? 90 : 0))
            .animation(.easeOut(duration: 0.16), value: expanded)
    }
}

struct DetailRow<Value: View>: View {
    let label: String
    let nested: Bool
    let value: Value

    init(_ label: String, nested: Bool = false, @ViewBuilder value: () -> Value) {
        self.label = label
        self.nested = nested
        self.value = value()
    }

    var body: some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .padding(.leading, nested ? Metrics.nestIndent : 0)
                .gridColumnAlignment(.leading)
            value
        }
    }
}

struct MonoText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: Metrics.mono, design: .monospaced))
    }
}

struct ExpandableRow: ViewModifier {
    let expanded: Bool
    let onTap: () -> Void
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: Metrics.rowRadius)
                    .fill(Color.primary.opacity(expanded || isHovered ? 0.06 : 0))
            )
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture(perform: onTap)
    }
}

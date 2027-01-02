import RedeployCore
import SwiftUI

struct AppRow: View {
    let app: AppStatus
    let expanded: Bool
    let toggleSkipped: () -> Void

    var body: some View {
        HStack(spacing: Metrics.columnGap) {
            Button(action: toggleSkipped) { SelectionCircle(checked: !app.skipped) }
                .buttonStyle(.plain)
            HStack(spacing: Metrics.columnGap) {
                AppIcon(image: app.icon)
                content
            }
            .opacity(app.skipped ? 0.45 : 1)
            .animation(.easeOut(duration: 0.12), value: app.skipped)
            Spacer(minLength: 0)
            Chevron(expanded: expanded)
        }
        .padding(.horizontal, Metrics.outer)
        .padding(.vertical, 6)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(app.config.name).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 6)
                if let pending = app.pending, !app.phase.isDeploying {
                    StatusLabel(text: pending.summary, color: .blue)
                        .monospacedDigit()
                        .fixedSize()
                }
                if let version = app.install?.version {
                    Text(version)
                        .font(.system(size: Metrics.small))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            subtitle
            if case .deploying(let step, let total, _, _) = app.phase {
                ProgressView(value: Double(step), total: Double(total))
                    .progressViewStyle(.linear)
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var subtitle: some View {
        Group {
            switch app.phase {
            case .deploying(let step, let total, let title, let startedAt):
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    let elapsed = Int(context.date.timeIntervalSince(startedAt))
                    let clock = "\(elapsed / 60):\(String(format: "%02d", elapsed % 60))"
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).lineLimit(2)
                        Text(step > 0 ? "Step \(step) of \(total) · \(clock)" : clock)
                    }
                }
                .foregroundStyle(.secondary)
            case .failed(_, let at):
                Text("Failed \(Format.relativeDateTime(at))").foregroundStyle(.red)
            case .idle:
                if let validity = app.validity {
                    TimelineView(.everyMinute) { context in
                        validityLine(validity, now: context.date)
                    }
                } else {
                    Text("Never deployed").foregroundStyle(.secondary)
                }
            }
        }
        .font(.system(size: Metrics.small))
        .monospacedDigit()
        .lineLimit(1)
    }

    private func validityLine(_ validity: DateInterval, now: Date) -> some View {
        let expiry = validity.end
        let color: Color = app.skipped ? .secondary
            : expiry <= now ? .red
            : Expiry.isNear(expiry, now: now) ? .orange
            : .secondary
        let deployed = max(app.install?.at ?? validity.start, validity.start)
        return Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 2) {
            GridRow {
                Text("Installed")
                Text(Format.shortDateTime(deployed))
                Text("·")
                Text(Format.ago(since: deployed, now: now))
            }
            .foregroundStyle(.secondary)
            GridRow {
                Text(expiry <= now ? "Expired" : "Expires")
                Text(Format.shortDateTime(expiry))
                if expiry > now {
                    Text("·")
                    Text("in \(Format.remaining(until: expiry, now: now))")
                }
            }
            .foregroundStyle(color)
        }
    }
}

private struct SelectionCircle: View {
    let checked: Bool

    var body: some View {
        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 19, weight: .light))
            .symbolRenderingMode(.palette)
            .foregroundStyle(checked ? Color.white : Color(nsColor: .tertiaryLabelColor), checked ? Color.accentColor : .clear)
            .contentTransition(.symbolEffect(.replace, options: .speed(1.3)))
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
    }
}

private struct AppIcon: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.tertiary)
            }
        }
        .frame(width: Metrics.appIconSize, height: Metrics.appIconSize)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.appIconRadius, style: .continuous))
    }
}

import RedeployCore
import SwiftUI

struct DeviceRow: View {
    let connection: Connection
    let name: String
    let udid: String
    let expanded: Bool

    var body: some View {
        HStack(spacing: Metrics.columnGap) {
            Image(systemName: connection.info?.model.hasPrefix("iPad") == true ? "ipad" : "iphone")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
                .frame(width: Metrics.iconSize, height: Metrics.iconSize)
            VStack(alignment: .leading, spacing: 1) {
                Text(connection.info?.name ?? name).fontWeight(.medium)
                Text(subtitle)
                    .font(.system(size: Metrics.small))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            status
            Chevron(expanded: expanded)
        }
        .padding(.horizontal, Metrics.outer)
        .padding(.vertical, 6)
        .fixedSize(horizontal: false, vertical: true)
        .help(udid)
        .contextMenu {
            Button("Copy UDID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(udid, forType: .string)
            }
        }
    }

    private var subtitle: String {
        if case .unreachable = connection { return "Same Wi-Fi? Unlocked?" }
        guard let info = connection.info else { return udid }
        return "\(info.model) · iOS \(info.osVersion)"
    }

    @ViewBuilder
    private var status: some View {
        switch connection {
        case .checking:
            ProgressView().controlSize(.mini)
        case .connected(let info):
            StatusLabel(text: info.transport?.label ?? "", color: .green)
        case .unreachable:
            StatusLabel(text: "Not reachable", color: .red)
        }
    }
}

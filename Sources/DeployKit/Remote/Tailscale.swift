import Foundation

/// The private network the phone downloads from when it isn't nearby.
public enum Tailscale {
    /// This Mac's name on the network, once it can serve HTTPS, which iOS insists on.
    public static func host() async throws -> String {
        let output = try await Shell.run("tailscale", ["status", "--json"])
        guard let status = try? JSON.decode(Status.self, from: Data(output.stdout.utf8)), status.BackendState == "Running" else {
            throw DeployFailure(kind: .tailscale, message: "Tailscale is not connected on this Mac", fix: "Open Tailscale and sign in")
        }
        guard let host = status.CertDomains?.first else {
            throw DeployFailure(
                kind: .tailscale, message: "HTTPS is off for this Tailscale network",
                fix: "Turn on HTTPS Certificates at https://login.tailscale.com/admin/dns"
            )
        }
        return host
    }

    /// Makes a local port reachable from the network under the same number, for as long as the task runs.
    static func serve(port: UInt16, log: URL) async throws {
        let output = try await Shell.run(
            "tailscale", ["serve", "--https=\(port)", "http://127.0.0.1:\(port)"], log: log, timeout: .seconds(24 * 60 * 60)
        )
        throw DeployFailure(kind: .tailscale, message: "tailscale serve stopped: \(output.stdout.trimmed)")
    }

    private struct Status: Decodable {
        let BackendState: String
        let CertDomains: [String]?
    }
}

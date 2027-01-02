import Foundation

/// Offers a built app to the phone as a link. Opening it and tapping Install makes iOS download the app.
struct RemoteInstall {
    private static let patience = Duration.seconds(30 * 60)
    /// The last megabytes are still on their way to the phone when this Mac has sent them all.
    private static let delivery = Duration.seconds(60)

    private static let manifestPath = "/manifest.plist"
    private static let appPath = "/app.ipa"

    let link: String
    private let server: FileServer

    static func prepare() async throws -> RemoteInstall {
        let host = try await Tailscale.host()
        let server = try await FileServer.start()
        return RemoteInstall(link: "https://\(host):\(server.port)", server: server)
    }

    /// Calls `onDownload` when the phone has taken the app, and returns once it is safe to exit.
    func offer(_ product: BuiltApp, as app: Config.App, to device: Config.Device, log: URL, onDownload: () throws -> Void) async throws {
        let scratch = FileManager.default.temporaryDirectory.appending(path: "ios-deploy-ipa-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let ipa = try await package(product, in: scratch, log: log)

        let (downloads, download) = AsyncStream<Void>.makeStream()
        server.serve([
            "/": .init(type: "text/html; charset=utf-8", content: page(for: app, version: product.version)),
            Self.manifestPath: .init(type: "text/xml", content: try manifest(for: app, version: product.version)),
            Self.appPath: .init(type: "application/octet-stream", content: ipa),
        ]) { path in
            if path == Self.appPath { download.yield() }
        }

        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            group.addTask { [server] in try await Tailscale.serve(port: server.port, log: log) }
            group.addTask {
                for await _ in downloads { return }
                throw CancellationError()
            }
            group.addTask {
                try await Task.sleep(for: Self.patience)
                throw DeployFailure(kind: .timedOut, message: "\(device.name) didn't download \(app.name) within \(Self.patience.formatted(.units()))")
            }
            try await group.next()
            try onDownload()
            try? await Task.sleep(for: Self.delivery)
        }
    }

    /// An .ipa is a zip with the app in a folder called Payload.
    private func package(_ product: BuiltApp, in scratch: URL, log: URL) async throws -> Data {
        let payload = scratch.appending(path: "Payload")
        try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: product.url, to: payload.appending(path: product.url.lastPathComponent))
        let ipa = scratch.appending(path: "app.ipa")
        let output = try await Shell.run(
            "ditto", ["-c", "-k", "--norsrc", "--noextattr", "--keepParent", payload.path, ipa.path], log: log, timeout: .seconds(5 * 60)
        )
        guard output.succeeded else { throw DeployFailure(kind: .unexpected, message: "Couldn't package the app: \(output.stdout.trimmed)") }
        return try Data(contentsOf: ipa, options: .mappedIfSafe)
    }

    private func manifest(for app: Config.App, version: String) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: ["items": [[
            "assets": [["kind": "software-package", "url": link + Self.appPath]],
            "metadata": ["bundle-identifier": app.bundleId, "bundle-version": version, "kind": "software", "title": app.name],
        ]]], format: .xml, options: 0)
    }

    private func page(for app: Config.App, version: String) -> Data {
        let name = app.name.replacing("&", with: "&amp;").replacing("<", with: "&lt;")
        return Data("""
        <!doctype html>
        <html lang="en">
        <meta name="viewport" content="width=device-width">
        <title>\(name)</title>
        <style>
        :root { color-scheme: light dark; font: 17px system-ui }
        body { display: grid; place-content: center; justify-items: center; min-height: 90vh; margin: 0 }
        h1 { margin: 0 }
        a { margin-top: 24px; padding: 14px 40px; border-radius: 14px; background: #06c; color: #fff; text-decoration: none }
        </style>
        <h1>\(name)</h1>
        <div>\(version)</div>
        <a href="itms-services://?action=download-manifest&amp;url=\(link)\(Self.manifestPath)">Install</a>
        </html>
        """.utf8)
    }
}

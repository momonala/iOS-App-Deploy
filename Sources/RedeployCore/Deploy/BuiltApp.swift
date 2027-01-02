import Foundation

/// The .app folder a build produced.
struct BuiltApp {
    let url: URL

    var version: String { info(of: url)["CFBundleShortVersionString"] as? String ?? "?" }

    /// Copies what is needed later out of the build folder, which can go away with its worktree.
    func install(at date: Date, launchProblem: String?, icon: URL) throws -> DeployRun.Install {
        let builtIcon = url.appending(path: "AppIcon60x60@2x.png")
        if FileManager.default.fileExists(atPath: builtIcon.path) {
            try FileManager.default.copyItem(at: builtIcon, to: icon)
        }
        let info = info(of: url)
        return DeployRun.Install(
            at: date,
            version: version,
            build: info["CFBundleVersion"] as? String ?? "?",
            profile: try ProvisioningProfile(contentsOf: url.appending(path: "embedded.mobileprovision")),
            executables: executables,
            launchProblem: launchProblem
        )
    }

    private var executables: Set<String> {
        let plugins = (try? FileManager.default.contentsOfDirectory(
            at: url.appending(path: "PlugIns"), includingPropertiesForKeys: nil
        )) ?? []
        return Set(([url] + plugins).compactMap { info(of: $0)["CFBundleExecutable"] as? String })
    }

    private func info(of bundle: URL) -> NSDictionary {
        NSDictionary(contentsOf: bundle.appending(path: "Info.plist")) ?? [:]
    }
}

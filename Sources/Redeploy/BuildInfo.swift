import Foundation
import os

let logger = Logger(subsystem: "mnalavadi.Redeploy", category: "app")

/// Written into Info.plist by build.sh.
enum BuildInfo {
    static let version = info("CFBundleShortVersionString")
    static let commit = info("RedeployCommit")

    private static func info(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?"
    }
}

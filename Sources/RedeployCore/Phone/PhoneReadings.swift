import Foundation

/// A value read off the phone, kept with the time it was read so the last good reading can be shown
/// while the phone is out of reach.
public struct Reading<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public let readAt: Date
    public let value: Value

    public init(readAt: Date, value: Value) {
        self.readAt = readAt
        self.value = value
    }
}

/// One entry of `pymobiledevice3 provision list`.
public struct InstalledProfile: Codable, Sendable, Equatable {
    public let bundleId: String
    public let uuid: String
    public let creationDate: Date
    public let expirationDate: Date

    private struct Raw: Decodable {
        let UUID: String
        let CreationDate: String
        let ExpirationDate: String
        let Entitlements: Entitlements
    }

    static func decode(_ json: Data) throws -> [InstalledProfile] {
        let formatter = Format.formatter("yyyy-MM-dd'T'HH:mm:ss", timeZone: .gmt)
        return try JSON.decode([Raw].self, from: json).compactMap { raw in
            guard let created = formatter.date(from: raw.CreationDate),
                  let expires = formatter.date(from: raw.ExpirationDate)
            else { return nil }
            return InstalledProfile(
                bundleId: raw.Entitlements.bundleId,
                uuid: raw.UUID,
                creationDate: created,
                expirationDate: expires
            )
        }
    }
}

extension [InstalledProfile] {
    /// iOS keeps superseded profiles until they expire, so only the newest per bundle ID counts.
    public func newest(for bundleId: String, signedWith uuid: String? = nil) -> InstalledProfile? {
        filter { $0.bundleId == bundleId || $0.uuid.caseInsensitiveCompare(uuid ?? "") == .orderedSame }
            .max { $0.creationDate < $1.creationDate }
    }

    /// The newest profile of each app extension under `bundleId`, by bundle ID.
    public func newestExtensions(of bundleId: String) -> [InstalledProfile] {
        Set(map(\.bundleId).filter { $0.hasPrefix(bundleId + ".") })
            .sorted()
            .compactMap { newest(for: $0) }
    }
}

/// A crash report on the phone, named `<executable>-yyyy-MM-dd-HHmmss.ips`.
public struct CrashReport: Codable, Sendable, Equatable {
    public let fileName: String
    public let process: String
    public let date: Date

    private struct FileList: Decodable {
        struct File: Decodable { let name: String }
        let files: [File]
    }

    /// Reads `devicectl device info files --domain-type systemCrashLogs`, keeping reports from
    /// `processes`, newest first. File names carry the phone's local time.
    static func decode(_ json: Data, processes: Set<String>, timeZone: TimeZone = .current) throws -> [CrashReport] {
        let formatter = Format.formatter("yyyy-MM-dd-HHmmss", timeZone: timeZone)
        return try JSON.decodeResult(FileList.self, from: json).files.compactMap { file in
            guard let match = file.name.wholeMatch(of: #/(.+)-(\d{4}-\d{2}-\d{2}-\d{6})\.ips/#),
                  processes.contains(String(match.1)),
                  let date = formatter.date(from: String(match.2))
            else { return nil }
            return CrashReport(fileName: file.name, process: String(match.1), date: date)
        }
        .sorted { $0.date > $1.date }
    }
}

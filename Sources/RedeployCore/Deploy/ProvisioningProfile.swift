import Foundation
import Security

public struct ProvisioningProfile: Codable, Sendable, Equatable {
    public let uuid: String
    public let teamID: String
    let bundleId: String
    public let creationDate: Date
    public let expirationDate: Date
    public let certificateExpirationDate: Date?

    /// The app may stop working when either runs out.
    public var expiresAt: Date { min(expirationDate, certificateExpirationDate ?? .distantFuture) }

    struct Unreadable: Error {}

    /// A .mobileprovision is a CMS envelope around an XML plist, so the plist can be cut straight out
    /// of the bytes without going through the Security framework.
    init(data: Data) throws {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { throw Unreadable() }

        let raw = try PropertyListDecoder().decode(Raw.self, from: data.subdata(in: start.lowerBound..<end.upperBound))
        uuid = raw.UUID
        teamID = raw.TeamIdentifier.first ?? ""
        bundleId = raw.Entitlements.bundleId
        creationDate = raw.CreationDate
        expirationDate = raw.ExpirationDate
        certificateExpirationDate = raw.DeveloperCertificates.compactMap { certificate in
            SecCertificateCreateWithData(nil, certificate as CFData).flatMap(SecCertificateCopyNotValidAfterDate) as Date?
        }.max()
    }

    init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    private struct Raw: Decodable {
        let UUID: String
        let TeamIdentifier: [String]
        let Entitlements: Entitlements
        let CreationDate: Date
        let ExpirationDate: Date
        let DeveloperCertificates: [Data]
    }
}

struct Entitlements: Decodable {
    private let applicationIdentifier: String

    private enum CodingKeys: String, CodingKey { case applicationIdentifier = "application-identifier" }

    /// The identifier without its team prefix. "*" in the wildcard profile that apps can share.
    var bundleId: String { String(applicationIdentifier.drop { $0 != "." }.dropFirst()) }
}

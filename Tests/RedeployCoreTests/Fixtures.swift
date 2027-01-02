import Foundation
import Testing
@testable import RedeployCore

/// A self-signed certificate that expires on 2027-12-09T13:33:08Z.
let certificate = "MIIBCzCBsaADAgECAgEBMAoGCCqGSM49BAMCMA8xDTALBgNVBAMMBFRlc3QwHhcNMjYwMTAxMDAwMDAwWhcNMjcxMjA5MTMzMzA4WjAPMQ0wCwYDVQQDDARUZXN0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEDlEnL3fR5swrLOKggfcDP6PGxTN/jgxW9GwjyCFGC2HARKjiCZ7ni/MQlYMoIIGGh5H5njpgICVAigiO6TN5qDAKBggqhkjOPQQDAgNJADBGAiEAoeO3QUmd9mfw0oeD6kmBd3wq9ejJyjbxfwfM0IKKvDECIQDDG5xxJ/kSffKRLycYUJDQNsk+62TfE/qXLJtXizeTRQ=="

func date(_ iso: String) -> Date { try! Date(iso, strategy: .iso8601) }

func profile(
    _ bundleId: String = "org.example.Demo", uuid: String = "UUID1", expires: Date = date("2027-12-22T00:00:00Z")
) -> Data {
    let plist = try! PropertyListSerialization.data(fromPropertyList: [
        "UUID": uuid, "TeamIdentifier": ["TEAM1"], "Entitlements": ["application-identifier": "TEAM1.\(bundleId)"],
        "CreationDate": date("2026-12-22T00:00:00Z"), "ExpirationDate": expires,
        "DeveloperCertificates": [Data(base64Encoded: certificate)!],
    ] as [String: Any], format: .xml, options: 0)
    return Data([0x30, 0x80]) + plist + Data([0xA0, 0x82])
}

func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "ios-deploy-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func poll(until isTrue: () -> Bool) async throws {
    let deadline = Date.now + 30
    while !isTrue() {
        try #require(Date.now < deadline)
        try await Task.sleep(for: .milliseconds(50))
    }
}

import Foundation
import Testing
@testable import RedeployCore

private let now = date("2026-10-30T10:00:00Z")

@Test(arguments: [("2027-12-22T00:00:00Z", "2027-12-09T13:33:08Z"), ("2027-01-01T00:00:00Z", "2027-01-01T00:00:00Z")])
func aSignatureLastsUntilItsProfileOrCertificateExpires(profileExpiry: String, expected: String) throws {
    let profile = try ProvisioningProfile(data: profile(expires: date(profileExpiry)))

    #expect(profile.teamID == "TEAM1")
    #expect(profile.expiresAt == date(expected))
    #expect(throws: ProvisioningProfile.Unreadable.self) { try ProvisioningProfile(data: Data("junk".utf8)) }
}

@Test(arguments: [("2026-12-22T00:00:00Z", "2027-12-09T13:33:08Z"), ("2026-12-23T00:00:00Z", "2027-12-30T00:00:00Z")])
func thePhonesProfileCountsOnlyWhenItIsNewer(createdOnPhone: String, expected: String) throws {
    let install = DeployRun.Install(
        at: now, version: "1", build: "1", profile: try ProvisioningProfile(data: profile()), executables: [], launchProblem: nil
    )
    let json = #"[{"UUID": "P", "CreationDate": "\#(createdOnPhone.dropLast())", "ExpirationDate": "2027-12-30T00:00:00", "Entitlements": {"application-identifier": "T.x"}}]"#
    let onPhone = try InstalledProfile.decode(Data(json.utf8))[0]

    #expect(Expiry.validity(of: install, onPhone: onPhone)?.end == date(expected))
}

@Test func onlyTheAppsExpiringProfilesAndTheSharedOneAreRemoved() throws {
    let directory = try temporaryDirectory()
    let now = date("2026-12-01T00:00:00Z")
    let soon = now + 30 * 86400
    for (name, id, expires) in [
        ("app", "org.x.App", soon), ("widget", "org.x.App.Widgets", soon), ("wildcard", "*", soon),
        ("fresh", "org.x.App", soon + 1), ("lookalike", "org.x.AppLite", soon),
    ] {
        try profile(id, expires: expires).write(to: directory.appending(path: name))
    }

    Signing.removeExpiringProfiles(for: "org.x.App", in: directory, now: now)

    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == ["fresh", "lookalike"])
}

@Test func buildIssuesPointAtTheLineXcodeShows() throws {
    let json = """
    {"errors": [
      {"issueType": "Swift Compiler Error", "message": "Cannot find 'x' in scope",
       "sourceURL": "file:///repo/My%20App/View.swift#EndingLineNumber=11&StartingColumnNumber=4&StartingLineNumber=11"},
      {"issueType": "Error", "message": "Other"}
    ]}
    """
    let issues = try BuildFailure.issues(in: Data(json.utf8))

    #expect(issues[0] == .init(file: "/repo/My App/View.swift", line: 12, message: "Cannot find 'x' in scope"))
    let failure = BuildFailure.classify(issues, status: 65)
    #expect(failure.kind == .build)
    #expect(failure.message == "View.swift:12:Cannot find 'x' in scope (and 1 more)")
}

@Test(arguments: [
    (["No profiles for 'x' were found", "No Accounts: Add a new account"], DeployFailure.Kind.noAppleAccount),
    (["Provisioning profile \"P\" doesn't include the Push Notifications capability."], .signing),
    (["codesign: errSecInternalComponent"], .keychainLocked),
    ([], .build),
])
func buildFailuresSayWhatToDoNext(messages: [String], kind: DeployFailure.Kind) {
    let issues = messages.map { DeployFailure.Issue(file: nil, line: nil, message: $0) }
    #expect(BuildFailure.classify(issues, status: 65).kind == kind)
}

@Test(arguments: [
    ("ERROR: The application failed to launch. (com.apple.dt.CoreDeviceError error 10002 (0x2712))\n   BSErrorCodeDescription = Locked",
     "The device is locked"),
    ("noise\nERROR: Unable to install. (com.apple.dt.CoreDeviceError error 3002 (0xBBA))\n  more", "Unable to install."),
    ("nothing useful", "devicectl gave no reason, see the log"),
])
func devicectlErrorsAreShortened(output: String, expected: String) {
    #expect(Devicectl.errorMessage(in: output) == expected)
}

@Test func installedProfilesResolveToTheNewestPerBundleID() throws {
    func entry(_ bundleId: String, _ uuid: String, _ created: String, _ expires: String) -> String {
        """
        {"UUID": "\(uuid)", "CreationDate": "\(created)", "ExpirationDate": "\(expires)",
         "Entitlements": {"application-identifier": "52K2BR328Z.\(bundleId)"}, "DER-Encoded-Profile": {"$hex": "30"}}
        """
    }
    let json = "[" + [
        entry("mnalavadi.Trace", "old", "2026-10-28T08:55:25", "2026-11-04T08:55:25"),
        entry("mnalavadi.Trace", "new", "2026-10-30T10:10:57", "2026-11-06T10:10:57"),
        entry("mnalavadi.Trace.TraceWidgets", "widget", "2026-10-30T10:10:55", "2026-11-06T10:10:55"),
        entry("*", "wildcard", "2026-10-31T10:00:00", "2027-10-31T10:00:00"),
    ].joined(separator: ",") + "]"

    let profiles = try InstalledProfile.decode(Data(json.utf8))

    #expect(profiles.newest(for: "mnalavadi.Trace")?.uuid == "new")
    #expect(profiles.newest(for: "mnalavadi.Trace")?.expirationDate == date("2026-11-06T10:10:57Z"))
    #expect(profiles.newest(for: "mnalavadi.Other") == nil)
    #expect(profiles.newest(for: "mnalavadi.Other", signedWith: "WILDCARD")?.uuid == "wildcard")
    #expect(profiles.newestExtensions(of: "mnalavadi.Trace").map(\.uuid) == ["widget"])
}

@Test func findsThePinnedPhoneAndItsTransport() throws {
    let json = """
    {"result": {"devices": [
      {"hardwareProperties": {"udid": "SIM-1", "marketingName": "iPhone 16"},
       "deviceProperties": {"name": "Simulator"}, "connectionProperties": {}},
      {"hardwareProperties": {"udid": "00008110-0000000000000001", "marketingName": "iPhone 13"},
       "deviceProperties": {"name": "Momo", "osVersionNumber": "26.7.1"},
       "connectionProperties": {"transportType": "localNetwork", "pairingState": "paired"}},
      {"hardwareProperties": {"udid": "UNPAIRED"}, "deviceProperties": {},
       "connectionProperties": {"transportType": "localNetwork", "pairingState": "unpaired"}}
    ]}}
    """
    let list = try JSON.decodeResult(DeviceList.self, from: Data(json.utf8))

    let phone = try #require(list.find(udid: "00008110-0000000000000001"))
    #expect(phone == DeviceInfo(name: "Momo", model: "iPhone 13", osVersion: "26.7.1", transport: .wifi))
    #expect(list.find(udid: "UNPAIRED")?.transport == nil)
}

@Test func phoneDetailsMapEcidTransportAndConnectionDate() throws {
    let details = """
    {"result": {
      "deviceProperties": {"osVersionNumber": "26.7.1", "osBuildUpdate": "23H30", "developerModeStatus": "enabled",
                           "ddiServicesAvailable": true, "screenViewingURL": "devices://device/open?id=6CD7"},
      "hardwareProperties": {"marketingName": "iPhone 13", "productType": "iPhone14,5", "hardwareModel": "D17AP",
                             "internalStorageCapacity": 128000000000, "serialNumber": "P39D", "udid": "0000", "ecid": 1234567890123456},
      "connectionProperties": {"transportType": "localNetwork", "tunnelState": "connected",
                               "lastConnectionDate": "2026-10-30T10:35:00.000Z"}
    }}
    """
    let phone = try PhoneDetails.decode(Data(details.utf8))
    #expect(phone.ecid == "1234567890123456")
    #expect(phone.transport == .wifi)
    #expect(phone.developerModeEnabled)
    #expect(phone.lastConnection == date("2026-10-30T10:35:00Z"))
}

@Test func batteryHealthIsFullChargeOverDesignCapacity() throws {
    let json = """
    {"CurrentCapacity": 97, "IsCharging": true, "ExternalConnected": true, "AdapterDetails": {"Watts": 15},
     "CycleCount": 1407, "DesignCapacity": 3208, "NominalChargeCapacity": 2464, "Temperature": 2459,
     "BatteryData": {"CycleCount": 1407}}
    """
    let battery = try BatterySnapshot.decode(Data(json.utf8), readAt: now)

    #expect(battery.healthPercent == 77)
    #expect(battery.cycleCount == 1407)
    #expect(battery.chargerWatts == 15)
    #expect(battery.temperatureCelsius == 24.59)
}

@Test func crashListKeepsOnlyTheAppsOwnReportsNewestFirst() throws {
    let names = [
        "Trace-2026-10-29-180107.ips", "Trace.cpu_resource-2026-10-20-172552.ips", "Retired",
        "SiriSearchFeedback-2026-10-23-145937.ips", "Trace-2026-10-30-091122.ips",
        "TraceWidgetsExtension-2026-10-01-080000.ips",
    ]
    let json = #"{"result": {"files": ["# + names.map { #"{"name": "\#($0)"}"# }.joined(separator: ",") + "]}}"
    let berlin = TimeZone(identifier: "Europe/Berlin")!

    let crashes = try CrashReport.decode(Data(json.utf8), processes: ["Trace", "TraceWidgetsExtension"], timeZone: berlin)

    #expect(crashes.map(\.fileName) == [
        "Trace-2026-10-30-091122.ips", "Trace-2026-10-29-180107.ips", "TraceWidgetsExtension-2026-10-01-080000.ips",
    ])
    #expect(crashes.first?.date == date("2026-10-30T08:11:22Z"))
}

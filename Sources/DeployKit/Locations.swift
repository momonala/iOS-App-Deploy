import Foundation

public enum Locations {
    public static let config = URL.homeDirectory.appending(path: ".config/ios-deploy/config.json")
    public static let support = URL.applicationSupportDirectory.appending(path: "ios-deploy")
    public static let runs = support.appending(path: "runs")
    public static let crashes = support.appending(path: "crashes")
    public static let xcodeProfiles = URL.libraryDirectory.appending(path: "Developer/Xcode/UserData/Provisioning Profiles")
}

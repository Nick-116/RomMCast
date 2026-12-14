import Foundation

/// One-time carry-over of settings from when the app was called RomM Player (bundle com.werhle.RommPlayer).
enum Migration {
    private static let legacyDomain = "com.werhle.RommPlayer"
    private static let keys = ["server", "deviceID", "pendingStreamingSession"]

    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "migratedFromRommPlayer"),
              let old = defaults.persistentDomain(forName: legacyDomain) else { return }
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = old[key] { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: "migratedFromRommPlayer")
    }
}

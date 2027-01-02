import Foundation

/// Settings saved under the app's earlier ID, copied over the first time it runs under the new one.
public enum EarlierSettings {
    public static let domain = "local.espy"

    /// Copies what isn't set yet. Does this once, and leaves the old settings where they are.
    public static func adopt(from earlier: String = domain, into defaults: UserDefaults = .standard) {
        let done = "adoptedEarlierSettings"
        guard !defaults.bool(forKey: done) else { return }
        for (key, value) in defaults.persistentDomain(forName: earlier) ?? [:] where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: done)
    }
}

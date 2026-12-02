import Foundation
import MinimalXCore

/// Persists lightweight user preferences for Minimal X in standard `UserDefaults`.
@MainActor
final class MinimalXPreferences {
    private enum Keys {
        static let minimalModeEnabled = "minimalModeEnabled"
        static let hideInlineComposer = "hideInlineComposer"
        static let webInspectorEnabled = "webInspectorEnabled"
        static let appearance = "appearance"
        static let didSeedV1DarkCookie = "didSeedV1DarkCookie"
        static let windowSession = "windowSession"
        static let idleRefreshSeconds = "idleRefreshSeconds"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var minimalModeEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.minimalModeEnabled) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.minimalModeEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.minimalModeEnabled)
        }
    }

    var hideInlineComposer: Bool {
        get {
            if defaults.object(forKey: Keys.hideInlineComposer) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.hideInlineComposer)
        }
        set {
            defaults.set(newValue, forKey: Keys.hideInlineComposer)
        }
    }

    var appearance: MinimalXAppearance {
        get {
            guard let raw = defaults.string(forKey: Keys.appearance),
                  let parsed = MinimalXAppearance(rawValue: raw) else {
                return MinimalXAppearance.defaultAppearance
            }
            return parsed
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.appearance)
        }
    }

    /// Windows open at the last quit (main window first), reopened on the next launch.
    var windowSession: [MinimalXWindowSnapshot] {
        get { MinimalXWindowSession.decode(defaults.data(forKey: Keys.windowSession)) }
        set { defaults.set(MinimalXWindowSession.encode(newValue), forKey: Keys.windowSession) }
    }

    /// Inactivity before a window auto-refreshes. Hidden default (5 minutes); overridable for diagnostics only.
    var idleRefreshInterval: TimeInterval {
        let raw = defaults.double(forKey: Keys.idleRefreshSeconds)
        return raw >= 5 ? raw : IdleRefreshSchedule.defaultInterval
    }

    var didSeedV1DarkCookie: Bool {
        get { defaults.bool(forKey: Keys.didSeedV1DarkCookie) }
        set { defaults.set(newValue, forKey: Keys.didSeedV1DarkCookie) }
    }

    var webInspectorEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.webInspectorEnabled) == nil {
                #if DEBUG
                return true
                #else
                return false
                #endif
            }
            return defaults.bool(forKey: Keys.webInspectorEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.webInspectorEnabled)
        }
    }
}

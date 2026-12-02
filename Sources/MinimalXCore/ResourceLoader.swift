import Foundation

/// Errors raised when required Minimal X runtime resources are missing or unreadable.
public enum MinimalXResourceError: Error, LocalizedError, Equatable, Sendable {
    case missingAppResource(name: String, extension: String, directory: String)
    case missingPackageResource(name: String, extension: String)
    case unreadableResource(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case let .missingAppResource(name, ext, directory):
            return "Missing bundled app resource '\(name).\(ext)' in '\(directory)'."
        case let .missingPackageResource(name, ext):
            return "Missing SwiftPM resource '\(name).\(ext)' in MinimalXCore module bundle."
        case let .unreadableResource(path, reason):
            return "Could not read resource at '\(path)': \(reason)"
        }
    }
}

/// Loads Minimal X web assets deterministically inside both `.app` bundles and `swift test`.
///
/// Inside a `.app` bundle, lookup is restricted strictly to `Bundle.main.resourceURL`
/// (`Contents/Resources`) so packaging mistakes fail loudly instead of silently reading from
/// a stale SwiftPM build directory on the developer's machine.
public struct MinimalXResourceLoader: Sendable {
    public struct Assets: Sendable, Equatable {
        public let ruleListJSON: String
        public let layoutCSS: String
        public let bridgeScript: String

        public init(ruleListJSON: String, layoutCSS: String, bridgeScript: String) {
            self.ruleListJSON = ruleListJSON
            self.layoutCSS = layoutCSS
            self.bridgeScript = bridgeScript
        }
    }

    private let appResourceDirectory: URL?
    private let allowModuleFallback: Bool

    /// Creates a loader using the current process bundle context.
    public init(mainBundle: Bundle = .main) {
        let isAppBundle = mainBundle.bundleURL.pathExtension.lowercased() == "app"
        if isAppBundle {
            self.appResourceDirectory = mainBundle.resourceURL
                ?? mainBundle.bundleURL
                    .appendingPathComponent("Contents", isDirectory: true)
                    .appendingPathComponent("Resources", isDirectory: true)
            self.allowModuleFallback = false
        } else {
            self.appResourceDirectory = nil
            self.allowModuleFallback = true
        }
    }

    /// Creates a loader explicitly pinned to a resource directory (for testing bundle isolation).
    public init(strictResourceDirectory: URL) {
        self.appResourceDirectory = strictResourceDirectory
        self.allowModuleFallback = false
    }

    /// Loads all three required assets (`minimal-rules.json`, `minimal-layout.css`, `minimal-bridge.js`).
    public func loadAssets() throws -> Assets {
        Assets(
            ruleListJSON: try loadTextResource(named: "minimal-rules", withExtension: "json"),
            layoutCSS: try loadTextResource(named: "minimal-layout", withExtension: "css"),
            bridgeScript: try loadTextResource(named: "minimal-bridge", withExtension: "js")
        )
    }

    /// Loads one UTF-8 text resource by name and extension.
    public func loadTextResource(named name: String, withExtension ext: String) throws -> String {
        let url = try locateResource(named: name, withExtension: ext)
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw MinimalXResourceError.unreadableResource(
                path: url.path,
                reason: error.localizedDescription
            )
        }
    }

    /// Resolves the exact file URL for one resource without falling back outside a `.app` bundle.
    public func locateResource(named name: String, withExtension ext: String) throws -> URL {
        if let directory = appResourceDirectory {
            let directCandidate = directory.appendingPathComponent("\(name).\(ext)")
            if FileManager.default.isReadableFile(atPath: directCandidate.path) {
                return directCandidate
            }
            throw MinimalXResourceError.missingAppResource(
                name: name,
                extension: ext,
                directory: directory.path
            )
        }

        if allowModuleFallback,
           let moduleURL = Bundle.module.url(forResource: name, withExtension: ext) {
            return moduleURL
        }

        throw MinimalXResourceError.missingPackageResource(name: name, extension: ext)
    }
}

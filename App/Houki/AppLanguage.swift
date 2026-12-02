import AppKit

/// The app's display language. `system` follows the macOS language order.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case korean = "ko"
    case japanese = "ja"

    var id: String { rawValue }

    /// Language names are shown in their own language so anyone can find theirs.
    var nativeName: String? {
        switch self {
        case .system: nil
        case .english: "English"
        case .korean: "한국어"
        case .japanese: "日本語"
        }
    }

    private static let key = "AppleLanguages"

    /// Reads only this app's own setting, not the system-wide language list.
    static var current: AppLanguage {
        guard let domain = Bundle.main.bundleIdentifier,
              let languages = UserDefaults.standard.persistentDomain(forName: domain)?[key] as? [String],
              let first = languages.first else { return .system }
        return AppLanguage(rawValue: String(first.prefix(2))) ?? .system
    }

    /// Takes effect the next time the app starts.
    static func apply(_ language: AppLanguage) {
        if language == .system {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: key)
        }
    }

    /// Starts a fresh copy of the app once this one has quit.
    static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }
}

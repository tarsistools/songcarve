import Foundation

/// Translations loaded from the bundled JSON files (Resources/Translations/<lang>.json).
/// Spanish is the source language: keys are the Spanish strings, so `.es` needs no table.
public enum Translations {
    public static let all: [AppLanguage: [String: String]] = load()

    private static func load() -> [AppLanguage: [String: String]] {
        var result: [AppLanguage: [String: String]] = [:]
        for language in AppLanguage.allCases where language != .es {
            guard let url = fileURL(for: language),
                  let data = try? Data(contentsOf: url),
                  let table = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { continue }
            result[language] = table
        }
        return result
    }

    private static func fileURL(for language: AppLanguage) -> URL? {
        let fm = FileManager.default
        if let dir = ProcessInfo.processInfo.environment["SONGCARVE_TRANSLATIONS_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("\(language.rawValue).json")
            if fm.fileExists(atPath: url.path) { return url }
        }
        if let url = Bundle.main.url(forResource: language.rawValue, withExtension: "json", subdirectory: "Translations") {
            return url
        }
        if let url = Bundle.main.url(forResource: language.rawValue, withExtension: "json") {
            return url
        }
        return nil
    }
}

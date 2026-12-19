import SwiftUI
import SongcarveCore

/// Publishes the selected interface language. Changing it re-renders the root views (`.id(loc.language)`).
@MainActor
final class LanguageStore: ObservableObject {
    static let shared = LanguageStore()

    @Published var language: AppLanguage {
        didSet {
            guard oldValue != language else { return }
            L10n.setLanguage(language)
        }
    }

    private init() {
        language = L10n.language
    }
}

import Foundation
import Security

// MARK: - App configuration

public enum AppConfig {
    public static let brand = "Songcarve"
    public static let company = "Tarsis Tools"
    public static let version = "2.3.0"
    /// Public Tarsis Tools website in Spanish (shown and linked from About).
    public static let companyWebsite = "https://tarsis-tools-web.tarsistools.workers.dev/es"
    /// Public product page.
    public static let website = "https://tarsis-tools-web.tarsistools.workers.dev/songcarve/"
    /// Purchase page. The website opens the Polar checkout when it is active.
    public static let purchaseURL = "https://tarsis-tools-web.tarsistools.workers.dev/songcarve/"
    public static let supportEmail = "tarsistools@gmail.com"
    /// Accumulated seconds of free playback allowed without a license.
    public static let previewSeconds = 60
    /// UserDefaults key that persists how many preview seconds have been used.
    public static let previewSecondsUsedKey = "songcarve.previewSecondsUsed"

    /// Polar organization and License Keys benefit (production).
    public static let polarOrganizationID = "ff1d1fc9-6f83-47bb-a8c6-1d4959c392ae"
    public static let polarLicenseBenefitID = "3d26c1ec-3830-4bc5-81f3-73ad487a7444"
    /// Offline grace period after the last successful validation.
    public static let offlineGraceDays = 14

    /// Product page in Spanish when the interface language is Spanish.
    public static func localizedWebsite(language: AppLanguage = L10n.language) -> String {
        language == .es ? website + "es.html" : website
    }
}

// MARK: - License models

public struct LicenseInfo: Codable, Equatable, Sendable {
    public var email: String
    public var status: String
    public var activationID: String
    public var lastValidatedAt: Date

    public init(email: String, status: String, activationID: String, lastValidatedAt: Date) {
        self.email = email
        self.status = status
        self.activationID = activationID
        self.lastValidatedAt = lastValidatedAt
    }

    public var isActive: Bool { status == "granted" }
}

public enum LicenseStatus: Equatable, Sendable {
    case unlicensed
    case licensed(LicenseInfo)
}

public enum LicenseError: LocalizedError, Equatable {
    case emptyKey
    case notFound
    case activationLimitReached
    case invalidKey
    case licenseNotActive
    case revoked
    case network
    case server(Int)
    case invalidResponse
    case keychain
    case notActivated

    public var errorDescription: String? {
        switch self {
        case .emptyKey:
            return T("Escribe o pega tu clave de licencia.")
        case .notFound:
            return T("No encontramos esa clave de licencia. Comprueba que la has copiado completa.")
        case .activationLimitReached:
            return T("Esta clave ya está activada en el máximo de 2 Macs. Desactívala en otro Mac o escribe a tarsistools@gmail.com.")
        case .invalidKey:
            return T("La clave de licencia no es válida. Comprueba que la has copiado completa.")
        case .licenseNotActive:
            return T("La licencia no está activa: puede haber sido revocada, deshabilitada o caducada.")
        case .revoked:
            return T("Tu licencia ya no es válida o la activación de este Mac fue desactivada. Vuelve a activarla o compra una nueva.")
        case .network:
            return T("No se pudo conectar con Polar para comprobar la licencia. Revisa tu conexión a Internet e inténtalo de nuevo.")
        case .server(let code):
            return TF("Polar respondió con un error (%d). Inténtalo de nuevo más tarde o escribe a tarsistools@gmail.com.", code)
        case .invalidResponse:
            return T("Polar devolvió una respuesta inesperada. Inténtalo de nuevo más tarde.")
        case .keychain:
            return T("No se pudo guardar la licencia en el Llavero de macOS.")
        case .notActivated:
            return T("No hay ninguna licencia activada en este Mac.")
        }
    }
}

// MARK: - Polar License Keys client

private struct StoredLicense: Codable, Equatable {
    var key: String
    var activationID: String
}

private enum LicenseKeychain {
    static let service = "com.taristools.songcarve.license"
    static let account = "polar-license"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func save(_ value: StoredLicense) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        SecItemDelete(baseQuery as CFDictionary)
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        let status = SecItemAdd(attributes as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func load() -> StoredLicense? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data,
              let value = try? JSONDecoder().decode(StoredLicense.self, from: data),
              !value.key.isEmpty, !value.activationID.isEmpty else { return nil }
        return value
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

private enum PolarLicenseClient {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpCookieStorage = nil
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    static func post(path: String, body: [String: Any]) async throws -> (status: Int, data: Data) {
        guard let url = URL(string: "https://api.polar.sh" + path) else { throw LicenseError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("curl/8.7.1", forHTTPHeaderField: "User-Agent")
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw LicenseError.invalidResponse }
            return (http.statusCode, data)
        } catch let error as LicenseError {
            throw error
        } catch is URLError {
            throw LicenseError.network
        } catch {
            throw LicenseError.network
        }
    }
}

private struct ActivationResponse: Decodable {
    struct LicenseKey: Decodable {
        struct Customer: Decodable {
            let email: String?
        }
        let key: String?
        let status: String
        let customer: Customer?
    }
    let id: String
    let licenseKey: LicenseKey

    enum CodingKeys: String, CodingKey {
        case id
        case licenseKey = "license_key"
    }
}

private struct ValidationResponse: Decodable {
    struct Customer: Decodable {
        let email: String?
    }
    struct Activation: Decodable {
        let id: String
    }
    let status: String
    let customer: Customer?
    let activation: Activation?
}

// MARK: - Polar license manager (one-time purchase, perpetual license)

/// One-time-purchase license system backed by Polar License Keys.
/// The app activates, validates and deactivates keys against Polar's public customer-portal
/// license API (`api.polar.sh`). The license key and activation ID are stored in the macOS Keychain.
public enum LicenseManager {
    static let legacyKeyDefaults = "songcarve.licenseKey"
    static let legacyFirstLaunchDefaults = "songcarve.firstLaunch"
    static let emailDefaults = "songcarve.polar.licenseEmail"
    static let statusDefaults = "songcarve.polar.licenseStatus"
    static let lastValidatedDefaults = "songcarve.polar.lastValidatedAt"

    public static let activationLabel = "Songcarve on macOS"

    // MARK: Persisted state

    public static var hasStoredCredentials: Bool {
        LicenseKeychain.load() != nil
    }

    public static var lastValidatedAt: Date? {
        let value = UserDefaults.standard.double(forKey: lastValidatedDefaults)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    static func storedEmail() -> String? {
        UserDefaults.standard.string(forKey: emailDefaults)
    }

    static func storedStatus() -> String? {
        UserDefaults.standard.string(forKey: statusDefaults)
    }

    static func storeMetadata(_ info: LicenseInfo) {
        let defaults = UserDefaults.standard
        defaults.set(info.email, forKey: emailDefaults)
        defaults.set(info.status, forKey: statusDefaults)
        defaults.set(info.lastValidatedAt.timeIntervalSince1970, forKey: lastValidatedDefaults)
    }

    static func clearLocalLicense() {
        LicenseKeychain.clear()
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: emailDefaults)
        defaults.removeObject(forKey: statusDefaults)
        defaults.removeObject(forKey: lastValidatedDefaults)
    }

    static func cleanupLegacyDefaults() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: legacyKeyDefaults)
        defaults.removeObject(forKey: legacyFirstLaunchDefaults)
    }

    // MARK: Local status

    public static func initialStatus(now: Date = Date()) -> LicenseStatus {
        cleanupLegacyDefaults()
        guard let credentials = LicenseKeychain.load(),
              let last = lastValidatedAt,
              (storedStatus() ?? "granted") == "granted",
              now.timeIntervalSince(last) <= Double(AppConfig.offlineGraceDays) * 86_400.0 else {
            return .unlicensed
        }
        let info = LicenseInfo(email: storedEmail() ?? "", status: "granted",
                               activationID: credentials.activationID, lastValidatedAt: last)
        return .licensed(info)
    }

    /// True when stored credentials exist but the offline grace period has elapsed.
    public static func needsValidation(now: Date = Date()) -> Bool {
        guard LicenseKeychain.load() != nil else { return false }
        guard let last = lastValidatedAt else { return true }
        return now.timeIntervalSince(last) > Double(AppConfig.offlineGraceDays) * 86_400.0
    }

    public static func offlineGraceDaysRemaining(now: Date = Date()) -> Int {
        guard let last = lastValidatedAt else { return 0 }
        let remaining = Double(AppConfig.offlineGraceDays) * 86_400.0 - now.timeIntervalSince(last)
        guard remaining > 0 else { return 0 }
        return max(1, Int(ceil(remaining / 86_400.0)))
    }

    // MARK: Activate (first time on this Mac)

    @discardableResult
    public static func activate(_ key: String, label: String = activationLabel) async throws -> LicenseInfo {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LicenseError.emptyKey }

        let result = try await PolarLicenseClient.post(path: "/v1/customer-portal/license-keys/activate", body: [
            "key": trimmed,
            "organization_id": AppConfig.polarOrganizationID,
            "label": label,
        ])
        switch result.status {
        case 200, 201:
            break
        case 403:
            throw LicenseError.activationLimitReached
        case 404:
            throw LicenseError.notFound
        case 422:
            throw LicenseError.invalidKey
        default:
            throw LicenseError.server(result.status)
        }

        let decoded: ActivationResponse
        do {
            decoded = try JSONDecoder().decode(ActivationResponse.self, from: result.data)
        } catch {
            throw LicenseError.invalidResponse
        }
        guard decoded.licenseKey.status == "granted" else { throw LicenseError.licenseNotActive }

        let savedKey = (decoded.licenseKey.key?.isEmpty == false ? decoded.licenseKey.key : nil) ?? trimmed
        let now = Date()
        let info = LicenseInfo(email: decoded.licenseKey.customer?.email ?? "",
                               status: decoded.licenseKey.status,
                               activationID: decoded.id,
                               lastValidatedAt: now)

        guard LicenseKeychain.save(StoredLicense(key: savedKey, activationID: decoded.id)) else {
            // Roll back the remote activation so the customer does not lose a device slot.
            _ = try? await PolarLicenseClient.post(path: "/v1/customer-portal/license-keys/deactivate", body: [
                "key": savedKey,
                "organization_id": AppConfig.polarOrganizationID,
                "activation_id": decoded.id,
            ])
            throw LicenseError.keychain
        }
        storeMetadata(info)
        return info
    }

    // MARK: Validate (on launch / periodically)

    @discardableResult
    public static func validateStoredLicense() async throws -> LicenseInfo {
        guard let credentials = LicenseKeychain.load() else { throw LicenseError.notActivated }
        let result = try await PolarLicenseClient.post(path: "/v1/customer-portal/license-keys/validate", body: [
            "key": credentials.key,
            "organization_id": AppConfig.polarOrganizationID,
            "activation_id": credentials.activationID,
            "benefit_id": AppConfig.polarLicenseBenefitID,
        ])
        switch result.status {
        case 200:
            break
        case 404:
            clearLocalLicense()
            throw LicenseError.revoked
        case 422:
            throw LicenseError.invalidResponse
        default:
            throw LicenseError.server(result.status)
        }

        let decoded: ValidationResponse
        do {
            decoded = try JSONDecoder().decode(ValidationResponse.self, from: result.data)
        } catch {
            throw LicenseError.invalidResponse
        }
        guard decoded.status == "granted", decoded.activation != nil else {
            clearLocalLicense()
            throw LicenseError.licenseNotActive
        }

        let now = Date()
        let previousEmail = storedEmail() ?? ""
        let info = LicenseInfo(email: decoded.customer?.email ?? previousEmail,
                               status: decoded.status,
                               activationID: credentials.activationID,
                               lastValidatedAt: now)
        storeMetadata(info)
        return info
    }

    // MARK: Deactivate this Mac

    public static func deactivateStoredLicense() async throws {
        guard let credentials = LicenseKeychain.load() else {
            clearLocalLicense()
            return
        }
        let result = try await PolarLicenseClient.post(path: "/v1/customer-portal/license-keys/deactivate", body: [
            "key": credentials.key,
            "organization_id": AppConfig.polarOrganizationID,
            "activation_id": credentials.activationID,
        ])
        switch result.status {
        case 200, 204, 404:
            // 404 means the activation no longer exists remotely, so local cleanup is still correct.
            clearLocalLicense()
        case 422:
            throw LicenseError.invalidResponse
        default:
            throw LicenseError.server(result.status)
        }
    }
}

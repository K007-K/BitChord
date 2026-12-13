// Resilient CredentialStoring wrapper that falls back when Apple Keychain lacks entitlements (e.g. Simulator builds).

import Foundation
import OSLog

/// Stores credentials in ``KeychainStore`` when available, falling back cleanly when the host
/// returns ``KeychainError/isUnavailable`` (for example `-34018` `errSecMissingEntitlement` on
/// ad-hoc signed Simulator builds without a Development Team).
///
/// On physical devices, unavailable-keychain fallback stays in process memory so secrets are never
/// written unencrypted to disk. On Simulator only, fallback entries persist inside Application
/// Support (excluded from backups) so multi-account logins survive relaunches during development.
public final class ResilientCredentialStore: CredentialStoring, @unchecked Sendable {
    private let keychain: KeychainStore
    private let fallbackDirectory: URL?

    private static let logger = Logger(subsystem: "com.music.bitchord", category: "Keychain")
    private static let stateLock = NSLock()
    private static var memoryByService: [String: [String: Data]] = [:]
    private static var loadedServices: Set<String> = []
    private static var loggedUnavailableServices: Set<String> = []

    public init(
        service: String = KeychainStore.defaultService,
        accessGroup: String? = nil,
        fallbackDirectory: URL? = nil
    ) {
        self.keychain = KeychainStore(service: service, accessGroup: accessGroup)
        self.fallbackDirectory = fallbackDirectory
    }

    public func data(forKey key: String) throws -> Data? {
        do {
            if let keychainData = try keychain.data(forKey: key) {
                setFallbackData(keychainData, forKey: key, persistSimulatorFile: false)
                return keychainData
            }
            return fallbackData(forKey: key)
        } catch let error as KeychainError where error.isUnavailable {
            logUnavailableOnce(error)
            return fallbackData(forKey: key)
        }
    }

    public func setData(_ data: Data?, forKey key: String) throws {
        do {
            try keychain.setData(data, forKey: key)
            setFallbackData(nil, forKey: key, persistSimulatorFile: true)
        } catch let error as KeychainError where error.isUnavailable {
            logUnavailableOnce(error)
            setFallbackData(data, forKey: key, persistSimulatorFile: true)
        }
    }

    private func logUnavailableOnce(_ error: KeychainError) {
        let shouldLog: Bool = Self.stateLock.withLock {
            Self.loggedUnavailableServices.insert(keychain.service).inserted
        }
        if shouldLog {
            Self.logger.warning("Keychain unavailable for \(self.keychain.service, privacy: .public) (\(String(describing: error), privacy: .public)); using fallback store")
        }
    }

    private func fallbackData(forKey key: String) -> Data? {
        let fileURL = simulatorFallbackFileURL()
        return Self.stateLock.withLock {
            loadSimulatorFallbackIfNeededLocked(fileURL: fileURL)
            return Self.memoryByService[keychain.service]?[key]
        }
    }

    private func setFallbackData(_ data: Data?, forKey key: String, persistSimulatorFile: Bool) {
        let fileURL = persistSimulatorFile ? simulatorFallbackFileURL() : nil
        Self.stateLock.withLock {
            if persistSimulatorFile {
                loadSimulatorFallbackIfNeededLocked(fileURL: fileURL)
            }
            var serviceMap = Self.memoryByService[keychain.service] ?? [:]
            if let data {
                serviceMap[key] = data
            } else {
                serviceMap.removeValue(forKey: key)
            }
            Self.memoryByService[keychain.service] = serviceMap
            if persistSimulatorFile, let fileURL {
                saveSimulatorFallbackLocked(serviceMap, to: fileURL)
            }
        }
    }

    private func simulatorFallbackFileURL() -> URL? {
        #if targetEnvironment(simulator)
        let dir = fallbackDirectory
            ?? URL.applicationSupportDirectory.appending(path: "BitChord", directoryHint: .isDirectory)
        let safeService = keychain.service.replacingOccurrences(of: "/", with: "_")
        return dir.appending(path: ".sim_credentials_\(safeService).json", directoryHint: .notDirectory)
        #else
        return nil
        #endif
    }

    private func loadSimulatorFallbackIfNeededLocked(fileURL: URL?) {
        guard let fileURL else { return }
        guard !Self.loadedServices.contains(keychain.service) else { return }
        Self.loadedServices.insert(keychain.service)
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return }
        do {
            let raw = try Data(contentsOf: fileURL)
            let encoded = try JSONDecoder().decode([String: String].self, from: raw)
            var decoded: [String: Data] = Self.memoryByService[keychain.service] ?? [:]
            for (k, b64) in encoded where decoded[k] == nil {
                if let value = Data(base64Encoded: b64) {
                    decoded[k] = value
                }
            }
            Self.memoryByService[keychain.service] = decoded
        } catch {
            Self.logger.error("Failed reading simulator fallback credentials: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveSimulatorFallbackLocked(_ map: [String: Data], to fileURL: URL) {
        do {
            let manager = FileManager.default
            if map.isEmpty {
                if manager.fileExists(atPath: fileURL.path(percentEncoded: false)) {
                    try manager.removeItem(at: fileURL)
                }
                return
            }
            let dir = fileURL.deletingLastPathComponent()
            try manager.createDirectory(at: dir, withIntermediateDirectories: true)
            let payload = map.mapValues { $0.base64EncodedString() }
            let encoded = try JSONEncoder().encode(payload)
            try encoded.write(to: fileURL, options: .atomic)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableURL = fileURL
            try? mutableURL.setResourceValues(values)
            try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path(percentEncoded: false))
        } catch {
            Self.logger.error("Failed writing simulator fallback credentials: \(error.localizedDescription, privacy: .public)")
        }
    }
}

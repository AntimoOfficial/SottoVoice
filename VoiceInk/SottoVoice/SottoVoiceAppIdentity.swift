import Foundation

enum SottoVoiceAppIdentity {
    static let appName = "SottoVoice"
    static let bundleIdentifier = "com.sottovoice.SottoVoice"
    static let loggerSubsystem = "com.sottovoice.SottoVoice"
    static let legacyBundleIdentifier = "com.prakashjoshipax.VoiceInk"

    static var applicationSupportDirectory: URL {
        applicationSupportBaseDirectory
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
    }

    static var legacyApplicationSupportDirectory: URL {
        applicationSupportBaseDirectory
            .appendingPathComponent(legacyBundleIdentifier, isDirectory: true)
    }

    static func migrateLegacyApplicationSupportIfNeeded() {
        let fileManager = FileManager.default
        let destination = applicationSupportDirectory
        let source = legacyApplicationSupportDirectory

        guard fileManager.fileExists(atPath: source.path) else {
            try? fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            return
        }

        if !fileManager.fileExists(atPath: destination.path) {
            do {
                try fileManager.copyItem(at: source, to: destination)
                return
            } catch {
                try? fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            }
        }

        copyLegacyItemIfMissing("WhisperModels", from: source, to: destination)
        copyLegacyItemIfMissing("LocalLLM", from: source, to: destination)
        copyLegacyItemIfMissing("Recordings", from: source, to: destination)
        copyLegacyItemIfMissing("default.store", from: source, to: destination)
        copyLegacyItemIfMissing("dictionary.store", from: source, to: destination)
        copyLegacyItemIfMissing("stats.store", from: source, to: destination)
    }

    private static var applicationSupportBaseDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    private static func copyLegacyItemIfMissing(_ name: String, from source: URL, to destination: URL) {
        let sourceURL = source.appendingPathComponent(name)
        let destinationURL = destination.appendingPathComponent(name)
        let fileManager = FileManager.default

        guard fileManager.fileExists(atPath: sourceURL.path),
              !fileManager.fileExists(atPath: destinationURL.path) else {
            return
        }

        try? fileManager.copyItem(at: sourceURL, to: destinationURL)
    }
}

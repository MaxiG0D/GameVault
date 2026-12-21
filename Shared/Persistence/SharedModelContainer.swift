import Foundation
import OSLog
import SwiftData
#if canImport(Security) && os(macOS)
import Security
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

enum SharedModelContainer {
    private static let logger = Logger(subsystem: "com.maxgariepy.GameVault", category: "Persistence")

    static let schema = Schema([
        GameEntry.self,
        PlaySession.self
    ])

    static var storeURL: URL {
        if let groupURL = writableAppGroupURL() {
            return groupURL.appendingPathComponent(AppConstants.storeFileName)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = appSupport.appendingPathComponent("GameVault", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(AppConstants.storeFileName)
    }

    static var hasCloudKitEntitlement: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil),
              let services = value as? [String] else {
            return false
        }
        return services.contains("CloudKit")
        #elseif targetEnvironment(simulator)
        return false
        #else
        return true
        #endif
    }

    static var cloudKitEnvironmentLabel: String {
        #if os(macOS)
        guard hasCloudKitEntitlement else { return "Local Only" }
        if let task = SecTaskCreateFromSelf(nil),
           let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-environment" as CFString, nil),
           let env = value as? String,
           !env.isEmpty {
            return env
        }
        return "Development"
        #elseif targetEnvironment(simulator)
        return "Simulator (Local)"
        #else
        return "Development"
        #endif
    }

    static func writableAppGroupURL() -> URL? {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroupID) else {
            return nil
        }
        do {
            try FileManager.default.createDirectory(at: groupURL, withIntermediateDirectories: true)
            let probe = groupURL.appendingPathComponent(".write-probe-\(UUID().uuidString)")
            try Data().write(to: probe, options: .atomic)
            try? FileManager.default.removeItem(at: probe)
            return groupURL
        } catch {
            return nil
        }
    }

    static func makeContainer(inMemory: Bool = false, enableCloudKit: Bool = true) -> ModelContainer {
        if inMemory {
            let configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            do {
                return try ModelContainer(for: schema, configurations: [configuration])
            } catch {
                fatalError("Failed to create in-memory GameVault ModelContainer: \(error)")
            }
        }

        let url = storeURL
        let usingAppGroup = writableAppGroupURL() != nil
        if enableCloudKit && hasCloudKitEntitlement {
            let cloudConfiguration = ModelConfiguration(
                schema: schema,
                url: url,
                cloudKitDatabase: .private(AppConstants.cloudKitContainerID)
            )
            if let container = try? ModelContainer(for: schema, configurations: [cloudConfiguration]) {
                logger.info("Initialized SwiftData container (cloudKitEnabled=true, usingAppGroup=\(usingAppGroup), inMemory=false)")
                return container
            }
            logger.error("CloudKit ModelContainer initialization failed; falling back to local store (usingAppGroup=\(usingAppGroup))")
        }

        let localConfiguration = ModelConfiguration(
            schema: schema,
            url: url,
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(for: schema, configurations: [localConfiguration])
            logger.info("Initialized SwiftData container (cloudKitEnabled=false, usingAppGroup=\(usingAppGroup), inMemory=false)")
            return container
        } catch {
            logger.error("Local ModelContainer initialization failed; falling back to in-memory store: \(error.localizedDescription)")
            let fallbackConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            return try! ModelContainer(for: schema, configurations: [fallbackConfiguration])
        }
    }

    static var isUsingAppGroupStorage: Bool {
        writableAppGroupURL() != nil
    }

    static func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

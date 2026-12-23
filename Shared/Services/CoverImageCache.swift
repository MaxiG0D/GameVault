import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
#endif

final class CoverImageCache: @unchecked Sendable {
    static let shared = CoverImageCache()

    private let memoryCache = NSCache<NSString, PlatformImage>()
    private let fileManager = FileManager.default
    private let lock = NSLock()

    private var cacheDirectory: URL {
        if let groupURL = SharedModelContainer.writableAppGroupURL() {
            let dir = groupURL.appendingPathComponent("Covers", isDirectory: true)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = caches.appendingPathComponent("GameVaultCovers", isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        memoryCache.countLimit = 250
    }

    func fileURL(for urlString: String) -> URL {
        let digest = SHA256.hash(data: Data(urlString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(hex).img")
    }

    func memoryCachedImage(for urlString: String?) -> PlatformImage? {
        guard let urlString, !urlString.isEmpty else { return nil }
        return lock.withLock { memoryCache.object(forKey: urlString as NSString) }
    }

    func cachedImage(for urlString: String?) -> PlatformImage? {
        guard let urlString, !urlString.isEmpty else { return nil }
        let key = urlString as NSString

        if let inMemory = lock.withLock({ memoryCache.object(forKey: key) }) {
            return inMemory
        }

        let path = fileURL(for: urlString)
        guard let data = try? Data(contentsOf: path),
              let image = PlatformImage(data: data) else {
            return nil
        }

        lock.withLock {
            memoryCache.setObject(image, forKey: key)
        }
        return image
    }

    /// Saves a picture to disk for later without holding it in memory. False when it could not be had.
    func download(_ urlString: String) async -> Bool {
        let target = fileURL(for: urlString)
        if fileManager.fileExists(atPath: target.path) { return true }
        guard let url = URL(string: urlString),
              let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { return false }
        return (try? data.write(to: target, options: .atomic)) != nil
    }

    func loadImage(from urlString: String?) async -> PlatformImage? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if let cached = cachedImage(for: urlString) {
            return cached
        }
        guard let url = URL(string: urlString) else { return nil }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let image = PlatformImage(data: data) else {
                return nil
            }
            let target = fileURL(for: urlString)
            try? data.write(to: target, options: .atomic)

            lock.withLock {
                memoryCache.setObject(image, forKey: urlString as NSString)
            }
            return image
        } catch {
            return nil
        }
    }

    func prefetch(urlStrings: [String?]) {
        let unique = Array(Set(urlStrings.compactMap { $0 }.filter { !$0.isEmpty }))
        Task.detached(priority: .utility) {
            for url in unique {
                if self.cachedImage(for: url) == nil {
                    _ = await self.loadImage(from: url)
                }
            }
            SharedModelContainer.reloadWidgets()
        }
    }
}

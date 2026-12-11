import UIKit
import SwiftUI
import CryptoKit

@MainActor
public final class ImageCacheService: ObservableObject {
    public static let shared = ImageCacheService()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 300
        c.totalCostLimit = 90 * 1024 * 1024
        return c
    }()

    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let diskDirectory: URL?

    private init() {
        if let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let dir = cachesDir.appendingPathComponent("SubMusicArtworkCache", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.diskDirectory = dir
        } else {
            self.diskDirectory = nil
        }
    }

    private func stableCacheKey(for urlString: String) -> String {
        guard var comps = URLComponents(string: urlString),
              let items = comps.queryItems, !items.isEmpty else {
            return urlString
        }
        let ephemeral: Set<String> = ["s", "t"]
        let filtered = items.filter { !ephemeral.contains($0.name) }
        comps.queryItems = filtered.sorted { $0.name < $1.name }
        return comps.string ?? urlString
    }

    private func diskFileUrl(for key: String) -> URL? {
        guard let dir = diskDirectory, let data = key.data(using: .utf8) else { return nil }
        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(hex)
    }

    public func cachedImage(for urlString: String) -> UIImage? {
        let key = stableCacheKey(for: urlString)
        return cache.object(forKey: key as NSString)
    }

    public func loadImage(from urlString: String) async -> UIImage? {
        let key = stableCacheKey(for: urlString)
        if let existing = cache.object(forKey: key as NSString) {
            return existing
        }

        if let diskUrl = diskFileUrl(for: key),
           FileManager.default.fileExists(atPath: diskUrl.path),
           let diskData = try? Data(contentsOf: diskUrl),
           let diskImage = UIImage(data: diskData) {
            let cost = Int(diskImage.size.width * diskImage.size.height * diskImage.scale * 4)
            self.cache.setObject(diskImage, forKey: key as NSString, cost: max(cost, 1))
            return diskImage
        }

        if let running = inFlight[key] {
            return await running.value
        }

        guard let url = URL(string: urlString) else { return nil }
        let targetDiskUrl = diskFileUrl(for: key)
        let task = Task<UIImage?, Never> {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else {
                return nil
            }
            if let targetDiskUrl = targetDiskUrl {
                DispatchQueue.global(qos: .utility).async {
                    try? data.write(to: targetDiskUrl, options: .atomic)
                }
            }
            let cost = Int(image.size.width * image.size.height * image.scale * 4)
            self.cache.setObject(image, forKey: key as NSString, cost: max(cost, 1))
            return image
        }
        inFlight[key] = task
        let result = await task.value
        inFlight.removeValue(forKey: key)
        return result
    }
}

@MainActor
public final class PlaybackProgressModel: ObservableObject {
    @Published public var currentTime: Double = 0
    @Published public var duration: Double = 0
}

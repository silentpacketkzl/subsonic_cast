import UIKit
import SwiftUI

@MainActor
public final class ImageCacheService: ObservableObject {
    public static let shared = ImageCacheService()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 250
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()

    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    private init() {}

    public func cachedImage(for urlString: String) -> UIImage? {
        return cache.object(forKey: urlString as NSString)
    }

    public func loadImage(from urlString: String) async -> UIImage? {
        if let existing = cache.object(forKey: urlString as NSString) {
            return existing
        }
        if let running = inFlight[urlString] {
            return await running.value
        }

        guard let url = URL(string: urlString) else { return nil }
        let task = Task<UIImage?, Never> {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else {
                return nil
            }
            let cost = Int(image.size.width * image.size.height * image.scale * 4)
            self.cache.setObject(image, forKey: urlString as NSString, cost: max(cost, 1))
            return image
        }
        inFlight[urlString] = task
        let result = await task.value
        inFlight.removeValue(forKey: urlString)
        return result
    }
}

@MainActor
public final class PlaybackProgressModel: ObservableObject {
    @Published public var currentTime: Double = 0
    @Published public var duration: Double = 0
}

import SwiftUI
import UIKit
import CoreImage

@MainActor
public final class ArtworkColorExtractor: ObservableObject {
    @Published public var primaryColor: Color = Color(red: 0.98, green: 0.18, blue: 0.28)
    @Published public var secondaryColor: Color = Color(red: 0.45, green: 0.16, blue: 0.72)

    private var lastUrlString: String?
    private let context = CIContext(options: [.workingColorSpace: NSNull()])

    public func updateColors(from urlString: String?) {
        guard let urlString = urlString, !urlString.isEmpty else {
            primaryColor = Color(red: 0.98, green: 0.18, blue: 0.28)
            secondaryColor = Color(red: 0.45, green: 0.16, blue: 0.72)
            return
        }
        guard urlString != lastUrlString else { return }
        lastUrlString = urlString

        guard let url = URL(string: urlString) else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let uiImage = UIImage(data: data),
                  let ciImage = CIImage(image: uiImage) else { return }

            let extent = ciImage.extent
            let topHalf = CGRect(x: extent.minX, y: extent.midY, width: extent.width, height: extent.height / 2)
            let bottomHalf = CGRect(x: extent.minX, y: extent.minY, width: extent.width, height: extent.height / 2)

            let topColor = averageColor(ciImage: ciImage, rect: topHalf)
            let bottomColor = averageColor(ciImage: ciImage, rect: bottomHalf)

            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.6)) {
                    if let top = topColor { self.primaryColor = Color(top) }
                    if let bottom = bottomColor { self.secondaryColor = Color(bottom) }
                }
            }
        }
    }

    private func averageColor(ciImage: CIImage, rect: CGRect) -> UIColor? {
        let extentVector = CIVector(x: rect.origin.x, y: rect.origin.y, z: rect.size.width, w: rect.size.height)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: ciImage,
            kCIInputExtentKey: extentVector
        ]),
        let outputImage = filter.outputImage else { return nil }

        var bitmap = [UInt8](repeating: 0, count: 4)
        context.render(
            outputImage,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: nil
        )

        var r = CGFloat(bitmap[0]) / 255.0
        var g = CGFloat(bitmap[1]) / 255.0
        var b = CGFloat(bitmap[2]) / 255.0

        // Boost saturation slightly and clamp brightness so ambient glow stays rich on dark background
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alpha: CGFloat = 1
        UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)
        sat = min(1.0, max(0.35, sat * 1.25))
        bri = min(0.75, max(0.28, bri))
        let adjusted = UIColor(hue: hue, saturation: sat, brightness: bri, alpha: 1.0)
        adjusted.getRed(&r, green: &g, blue: &b, alpha: &alpha)
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}

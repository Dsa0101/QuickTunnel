import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

public enum QRCodeGenerator {
    private static let context = CIContext()

    public static func generate(from string: String, dimension: CGFloat = 240) -> NSImage? {
        let data = Data(string.utf8)
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }

        let extent = outputImage.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }

        let scale = max(1, floor(dimension / extent.width))
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: dimension, height: dimension))
    }
}

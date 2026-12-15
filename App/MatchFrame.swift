import UIKit

struct MatchFrame {
    var pads = Array(repeating: BFInput(), count: 4)
    var players: UInt32 = 1
    var captureMask: UInt32 = 0
}

// The GPU mapping only lives for the callback. Copy each requested cell once,
// preserving its padded stride and native channel order for Core Graphics.
private func receiveView(_ context: UnsafeMutableRawPointer?, _ seat: UInt32,
                         _ width: UInt32, _ height: UInt32, _ stride: UInt32,
                         _ bgra: Bool, _ pixels: UnsafePointer<UInt8>?) {
    guard let context, let pixels, (1...3).contains(seat) else { return }
    let bytes = CFDataCreate(nil, pixels, Int(stride) * Int(height))!
    guard let provider = CGDataProvider(data: bytes) else { return }
    let format: CGBitmapInfo = bgra
        ? [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)]
        : [.byteOrder32Big, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)]
    let views = context.assumingMemoryBound(to: CGImage?.self)
    views[Int(seat)] = CGImage(width: Int(width), height: Int(height),
        bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Int(stride),
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format,
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
}

struct MatchResult {
    var states = Array(repeating: BFStatus(), count: 4)
    var cells = Array(repeating: BFCell(), count: 4)
    var images = Array<CGImage?>(repeating: nil, count: 4)

    mutating func draw(_ handle: UnsafeMutableRawPointer, _ frame: MatchFrame) -> Bool {
        images.withUnsafeMutableBufferPointer { views in
            bf_frame(handle, frame.pads, &states, &cells, frame.players,
                     frame.captureMask, views.baseAddress, receiveView)
        }
    }
}

extension BFCell {
    var rect: CGRect { CGRect(x: Int(x), y: Int(y), width: Int(width), height: Int(height)) }
}

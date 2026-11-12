// Turns Wouter's icon artwork (Tools/AppIconSource.png, 12 Nov 2026) into the app's icon files.
// The artwork arrives with rounded corners and a light rim baked in; iOS rounds the corners itself, so this
// crops just inside the rim, fills the corners with the background, and writes:
//   AppIcon.appiconset: AppIcon.png and AppIcon-Dark.png (the same; the artwork is already dark),
//                       AppIcon-Tinted.png (grayscale, for tinted home screens)
//   AppMark.imageset:   AppMark.png (512 px), the icon shown inside the app (About)
// Run from the repo root:
//
//     swift ios/GSPOT/Tools/prepare-app-icon.swift

import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

let tools = URL(fileURLWithPath: "ios/GSPOT/Tools")
let assets = URL(fileURLWithPath: "ios/GSPOT/GSPOT/Assets.xcassets")
let space = CGColorSpace(name: CGColorSpace.sRGB)!

let sourceURL = tools.appendingPathComponent("AppIconSource.png")
guard let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let source = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fatalError("Can't read \(sourceURL.path)") }

// Read the pixels once (RGBA, top-left origin).
let width = source.width, height = source.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let reader = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
reader.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
func brightness(_ x: Int, _ y: Int) -> Int {
    let i = (y * width + x) * 4  // CGContext memory starts at the top row
    return Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])
}

// The rounded shape's edges: the first pixel that isn't pure black (outside is exactly 0). Top and bottom are read in a column
// beside the glass, so the glow under the glass can't be mistaken for the edge.
let mid = width / 2
let side0 = width * 27 / 100  // past the rounded corner, left of the glass
let left = (0..<mid).first { brightness($0, height / 2) > 5 }!
let right = (mid..<width).reversed().first { brightness($0, height / 2) > 5 }!
let top = (0..<height / 2).first { brightness(side0, $0) > 5 }!
let bottom = (height / 2..<height).reversed().first { brightness(side0, $0) > 5 }!
// The corner radius, from where the diagonal first meets the shape.
let diagonal = (0..<mid).first { brightness(left + $0, top + $0) > 5 }!
let radius = Double(diagonal) / (1 - 1 / 2.0.squareRoot())
print("shape: x \(left)…\(right), y \(top)…\(bottom), corner radius ≈ \(Int(radius))")

// Crop inside the light rim, as a square.
let inset = 34.0
let shape = CGRect(x: Double(left), y: Double(top), width: Double(right - left), height: Double(bottom - top))
let side = min(shape.width, shape.height) - 2 * inset
let crop = CGRect(x: shape.midX - side / 2, y: shape.midY - side / 2, width: side, height: side).integral
let cropped = source.cropping(to: crop)!

// The background colour: the average just inside the rim, halfway down each side.
var sum = [0, 0, 0], count = 0
for (x, y) in [(Int(crop.minX) + 6, height / 2), (Int(crop.maxX) - 6, height / 2), (mid, Int(crop.maxY) - 6)] {
    for dy in -20...20 { let i = ((y + dy) * width + x) * 4; for c in 0..<3 { sum[c] += Int(pixels[i + c]) }; count += 1 }
}
let fill = CIColor(red: CGFloat(sum[0]) / CGFloat(count) / 255, green: CGFloat(sum[1]) / CGFloat(count) / 255,
                   blue: CGFloat(sum[2]) / CGFloat(count) / 255, colorSpace: space)!

let context = CIContext(options: [.workingColorSpace: space, .outputColorSpace: space])

/// The square icon at `size`: the artwork inside a feathered rounded square, the background in the corners.
func icon(size: Int, grayscale: Bool = false) -> CGImage {
    let scale = Double(size) / side
    let extent = CGRect(x: 0, y: 0, width: size, height: size)
    var art = CIImage(cgImage: cropped)
        .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        .cropped(to: extent)

    // The shape's own corner, moved in by the inset, so the rim on the curve goes too.
    let r = CGFloat(max(radius - inset, 0) * scale)
    let maskContext = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    maskContext.setFillColor(gray: 1, alpha: 1)
    maskContext.addPath(CGPath(roundedRect: extent.insetBy(dx: CGFloat(size) * 0.004, dy: CGFloat(size) * 0.004),
                               cornerWidth: r, cornerHeight: r, transform: nil))
    maskContext.fillPath()
    let mask = CIImage(cgImage: maskContext.makeImage()!)
        .clampedToExtent()
        .applyingGaussianBlur(sigma: Double(size) / 256)
        .cropped(to: extent)

    let background = CIImage(color: fill).cropped(to: extent)
    art = art.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: background, kCIInputMaskImageKey: mask])
    if grayscale {
        art = art.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputBrightnessKey: 0.02, kCIInputContrastKey: 1.1])
    }
    return context.createCGImage(art, from: extent, format: .RGBA8, colorSpace: space)!
}

/// Writes an opaque PNG (the App Store rejects icons with an alpha channel).
func write(_ image: CGImage, to url: URL) {
    let opaque = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                           space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    opaque.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, opaque.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Can't write \(url.path)") }
    print("wrote \(url.path)")
}

let iconSet = assets.appendingPathComponent("AppIcon.appiconset")
write(icon(size: 1024), to: iconSet.appendingPathComponent("AppIcon.png"))
write(icon(size: 1024), to: iconSet.appendingPathComponent("AppIcon-Dark.png"))
write(icon(size: 1024, grayscale: true), to: iconSet.appendingPathComponent("AppIcon-Tinted.png"))

let markSet = assets.appendingPathComponent("AppMark.imageset")
try FileManager.default.createDirectory(at: markSet, withIntermediateDirectories: true)
write(icon(size: 512), to: markSet.appendingPathComponent("AppMark.png"))
try """
{
  "images" : [
    { "filename" : "AppMark.png", "idiom" : "universal" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
""".write(to: markSet.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

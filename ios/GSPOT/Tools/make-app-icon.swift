// Draws the Splitsy app icon (docs/DESIGN.md): a full stout pint in a tulip glass, a domed cream head over
// ruby-black stout, and a thin gold line right where the cream meets the stout. No letters, no logos.
// Also draws `LaunchMark`, the empty glass the system launch screen shows before the pour starts.
// Run from the repo root:
//
//     swift ios/GSPOT/Tools/make-app-icon.swift
//
// The glass, colours and proportions mirror `TulipGlass`, `PintMark` and `PintColor` in the app.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let assets = URL(fileURLWithPath: "ios/GSPOT/GSPOT/Assets.xcassets")
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: white, green: white, blue: white, alpha: alpha)
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

struct Palette {
    let background: CGColor
    let glow: CGColor
    let headTop, head, headShade, headCollar: CGColor
    let ruby, rubyDeep, stout: CGColor
    let line: CGColor

    static let standard = Palette(
        background: rgb(0x0E0C0A), glow: rgb(0x4A3220, 0.55),
        headTop: rgb(0xFBF5E8), head: rgb(0xF1E6CF), headShade: rgb(0xD8C39C), headCollar: rgb(0xC9AE84),
        ruby: rgb(0x5A1E12), rubyDeep: rgb(0x1A0907), stout: rgb(0x080403),
        line: rgb(0xC9A24B)
    )

    /// For the tinted icon: grayscale on black; the system applies the tint.
    static let tinted = Palette(
        background: gray(0), glow: gray(0.18, 0.5),
        headTop: gray(1), head: gray(0.94), headShade: gray(0.8), headCollar: gray(0.7),
        ruby: gray(0.2), rubyDeep: gray(0.09), stout: gray(0.04),
        line: gray(0.92)
    )
}

/// `TulipGlass.sides(in:)` in CoreGraphics (y grows downwards after the flip in `canvas`).
func sides(in rect: CGRect) -> CGMutablePath {
    let w = rect.width, h = rect.height, cx = rect.midX
    func x(_ half: CGFloat, _ side: CGFloat) -> CGFloat { cx + side * half * w }
    func y(_ t: CGFloat) -> CGFloat { rect.minY + t * h }
    let rimHalf: CGFloat = 0.43, bellyHalf: CGFloat = 0.5, baseHalf: CGFloat = 0.31, bellyY: CGFloat = 0.22
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x(rimHalf, -1), y: y(0)))
    p.addCurve(to: CGPoint(x: x(bellyHalf, -1), y: y(bellyY)),
               control1: CGPoint(x: x(0.46, -1), y: y(0.06)), control2: CGPoint(x: x(bellyHalf, -1), y: y(0.13)))
    p.addCurve(to: CGPoint(x: x(baseHalf, -1), y: y(1)),
               control1: CGPoint(x: x(bellyHalf, -1), y: y(0.40)), control2: CGPoint(x: x(0.33, -1), y: y(0.66)))
    p.addLine(to: CGPoint(x: x(baseHalf, 1), y: y(1)))
    p.addCurve(to: CGPoint(x: x(bellyHalf, 1), y: y(bellyY)),
               control1: CGPoint(x: x(0.33, 1), y: y(0.66)), control2: CGPoint(x: x(bellyHalf, 1), y: y(0.40)))
    p.addCurve(to: CGPoint(x: x(rimHalf, 1), y: y(0)),
               control1: CGPoint(x: x(bellyHalf, 1), y: y(0.13)), control2: CGPoint(x: x(0.46, 1), y: y(0.06)))
    return p
}

func canvas(width: Int, height: Int, opaque: Bool) -> CGContext {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    return context
}

/// The glass in `g`, like `PintMark`: full and settled when `full`, otherwise empty.
func drawPint(_ context: CGContext, glass g: CGRect, palette: Palette, full: Bool) {
    let w = g.width, h = g.height
    func y(_ t: CGFloat) -> CGFloat { g.minY + t * h }
    let outline = max(1, w * 0.018)
    let glassRect = g.insetBy(dx: outline / 2, dy: outline / 2)
    let closed = sides(in: glassRect)
    closed.closeSubpath()
    let bottom = y(0.92)
    let surface = full ? y(0) : bottom
    let split = y(0.17)

    context.saveGState()
    context.addPath(closed)
    context.clip()
    context.setFillColor(gray(1, 0.04))
    context.fill(CGRect(x: g.minX, y: g.minY, width: w, height: surface - g.minY))
    if full {
        context.saveGState()
        context.clip(to: CGRect(x: g.minX, y: split, width: w, height: bottom - split))
        context.drawLinearGradient(
            gradient([palette.ruby, palette.rubyDeep, palette.stout, palette.stout, palette.rubyDeep, palette.ruby.copy(alpha: 0.85)!],
                     [0, 0.12, 0.35, 0.65, 0.88, 1]),
            start: CGPoint(x: g.minX, y: 0), end: CGPoint(x: g.maxX, y: 0), options: [])
        context.drawLinearGradient(gradient([palette.ruby.copy(alpha: 0)!, palette.ruby.copy(alpha: 0.45)!]),
                                   start: CGPoint(x: 0, y: bottom - h * 0.16), end: CGPoint(x: 0, y: bottom), options: [])
        context.restoreGState()

        context.saveGState()
        context.clip(to: CGRect(x: g.minX, y: surface, width: w, height: split - surface))
        context.drawLinearGradient(gradient([palette.headTop, palette.head, palette.headShade], [0, 0.55, 1]),
                                   start: CGPoint(x: 0, y: surface), end: CGPoint(x: 0, y: split), options: [])
        context.drawLinearGradient(gradient([palette.headCollar.copy(alpha: 0)!, palette.headCollar.copy(alpha: 0.55)!]),
                                   start: CGPoint(x: 0, y: split - h * 0.035), end: CGPoint(x: 0, y: split), options: [])
        context.restoreGState()
        context.saveGState()
        context.clip(to: CGRect(x: g.minX, y: split, width: w, height: h * 0.025))
        context.drawLinearGradient(gradient([palette.headCollar.copy(alpha: 0.75)!, palette.rubyDeep.copy(alpha: 0)!]),
                                   start: CGPoint(x: 0, y: split), end: CGPoint(x: 0, y: split + h * 0.025), options: [])
        context.restoreGState()
    }
    // The thick clear base.
    context.saveGState()
    context.clip(to: CGRect(x: g.minX, y: bottom, width: w, height: g.maxY - bottom))
    context.drawLinearGradient(gradient([gray(1, 0.05), gray(1, 0.12)]), start: CGPoint(x: 0, y: bottom), end: CGPoint(x: 0, y: g.maxY), options: [])
    context.restoreGState()
    context.setFillColor(gray(1, 0.14))
    context.fill(CGRect(x: g.minX, y: bottom, width: w, height: max(0.5, h * 0.004)))
    // Reflections.
    for (dx, alpha, width) in [(-0.34, 0.16, 0.055), (0.30, 0.07, 0.025)] as [(CGFloat, CGFloat, CGFloat)] {
        let reflection = CGMutablePath()
        reflection.move(to: CGPoint(x: g.midX + w * dx, y: g.minY + h * 0.09))
        reflection.addQuadCurve(to: CGPoint(x: g.midX + w * dx * 0.62, y: g.minY + h * 0.86),
                                control: CGPoint(x: g.midX + w * dx * 1.24, y: g.minY + h * 0.40))
        context.addPath(reflection)
        context.setStrokeColor(gray(1, alpha))
        context.setLineWidth(max(1, w * width))
        context.setLineCap(.round)
        context.strokePath()
    }
    context.restoreGState()

    if full {
        // The head domes slightly above the rim.
        let left = CGPoint(x: g.midX - w * 0.42, y: g.minY)
        let right = CGPoint(x: g.midX + w * 0.42, y: g.minY)
        let lift = h * 0.035 * 1.3
        let dome = CGMutablePath()
        dome.move(to: left)
        dome.addCurve(to: right, control1: CGPoint(x: left.x + w * 0.12, y: g.minY - lift),
                      control2: CGPoint(x: right.x - w * 0.12, y: g.minY - lift))
        dome.closeSubpath()
        context.addPath(dome)
        context.setFillColor(palette.headTop)
        context.fillPath()
    }

    context.addPath(sides(in: glassRect))
    context.setStrokeColor(gray(1, 0.26))
    context.setLineWidth(outline)
    context.setLineJoin(.round)
    context.strokePath()

    if full {
        context.setStrokeColor(palette.line)
        context.setLineWidth(max(1.5, w * 0.024))
        context.setLineCap(.butt)
        context.move(to: CGPoint(x: g.midX - w * 0.56, y: split))
        context.addLine(to: CGPoint(x: g.midX + w * 0.56, y: split))
        context.strokePath()
    }
}

func icon(_ palette: Palette) -> CGImage {
    let size = 1024
    let s = CGFloat(size)
    let context = canvas(width: size, height: size, opaque: true)
    context.setFillColor(palette.background)
    context.fill(CGRect(x: 0, y: 0, width: s, height: s))
    let glowCenter = CGPoint(x: s / 2, y: s * 0.44)
    context.drawRadialGradient(gradient([palette.glow, palette.background.copy(alpha: 0)!]), startCenter: glowCenter, startRadius: 0,
                               endCenter: glowCenter, endRadius: s * 0.55, options: [])

    let h = s * 0.74
    let w = h * 0.52
    let glass = CGRect(x: (s - w) / 2, y: s * 0.52 - h / 2, width: w, height: h)
    // A soft shadow under the glass.
    let shadowCenter = CGPoint(x: s / 2, y: glass.maxY + h * 0.01)
    context.drawRadialGradient(gradient([gray(0, 0.55), gray(0, 0)]), startCenter: shadowCenter, startRadius: 0,
                               endCenter: shadowCenter, endRadius: w * 0.55, options: [])
    drawPint(context, glass: glass, palette: palette, full: true)
    return context.makeImage()!
}

/// The empty glass, in a frame of `PintMark`'s proportions at `LaunchView.markWidth` points.
func launchMark(scale: Int) -> CGImage {
    let markWidth: CGFloat = 96
    let sideRoom: CGFloat = 0.1, topRoom: CGFloat = 0.04, aspect: CGFloat = 0.52
    let glassWidth = markWidth / (1 + 2 * sideRoom)
    let glassHeight = glassWidth / aspect
    let markHeight = glassHeight * (1 + topRoom)
    let context = canvas(width: Int((markWidth * CGFloat(scale)).rounded()), height: Int((markHeight * CGFloat(scale)).rounded()), opaque: false)
    context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let glass = CGRect(x: glassWidth * sideRoom, y: glassHeight * topRoom, width: glassWidth, height: glassHeight)
    drawPint(context, glass: glass, palette: .standard, full: false)
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't write \(url.path)") }
    print("Wrote \(url.path)")
}

let iconSet = assets.appendingPathComponent("AppIcon.appiconset")
write(icon(.standard), to: iconSet.appendingPathComponent("AppIcon.png"))
write(icon(.standard), to: iconSet.appendingPathComponent("AppIcon-Dark.png"))
write(icon(.tinted), to: iconSet.appendingPathComponent("AppIcon-Tinted.png"))

let launchSet = assets.appendingPathComponent("LaunchMark.imageset")
write(launchMark(scale: 1), to: launchSet.appendingPathComponent("LaunchMark.png"))
write(launchMark(scale: 2), to: launchSet.appendingPathComponent("LaunchMark@2x.png"))
write(launchMark(scale: 3), to: launchSet.appendingPathComponent("LaunchMark@3x.png"))

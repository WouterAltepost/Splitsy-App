// Draws the placeholder app icon (docs/DESIGN.md): an abstract tulip pint on stout, cream head, and a thin
// gold line where the split should be. No letters, no logos. Writes the three 1024 px variants into the
// asset catalog. Run from the repo root:
//
//     swift ios/GSPOT/Tools/make-app-icon.swift
//
// The glass outline and proportions match `TulipGlass` and `PintMark` in the app.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let outputDirectory = URL(fileURLWithPath: "ios/GSPOT/GSPOT/Assets.xcassets/AppIcon.appiconset")

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: white, green: white, blue: white, alpha: alpha)
}

struct Palette {
    let background: CGColor
    let glow: CGColor
    let headTop: CGColor
    let headBottom: CGColor
    let stoutEdge: CGColor
    let stoutMiddle: CGColor
    let glassBase: CGColor
    let outline: CGColor
    let highlight: CGColor
    let line: CGColor

    static let standard = Palette(
        background: rgb(0x0E0C0A), glow: rgb(0x3A2A18, 0.55),
        headTop: rgb(0xF3E9D7), headBottom: rgb(0xD9C7A6),
        stoutEdge: rgb(0x3B1A10), stoutMiddle: rgb(0x0B0605),
        glassBase: gray(1, 0.14), outline: gray(1, 0.22), highlight: gray(1, 0.12),
        line: rgb(0xC9A24B)
    )

    /// For the tinted icon: grayscale on black; the system applies the tint.
    static let tinted = Palette(
        background: gray(0), glow: gray(0.18, 0.5),
        headTop: gray(1), headBottom: gray(0.82),
        stoutEdge: gray(0.16), stoutMiddle: gray(0.05),
        glassBase: gray(1, 0.18), outline: gray(1, 0.3), highlight: gray(1, 0.14),
        line: gray(0.92)
    )
}

/// `TulipGlass.path(in:)`, in CoreGraphics (y grows downwards after the flip below).
func tulip(in rect: CGRect) -> CGPath {
    let w = rect.width, h = rect.height, cx = rect.midX
    func x(_ half: CGFloat, _ side: CGFloat) -> CGFloat { cx + side * half * w }
    func y(_ t: CGFloat) -> CGFloat { rect.minY + t * h }
    let rimHalf: CGFloat = 0.42, bellyHalf: CGFloat = 0.5, baseHalf: CGFloat = 0.3, bellyY: CGFloat = 0.24

    let p = CGMutablePath()
    p.move(to: CGPoint(x: x(rimHalf, -1), y: y(0)))
    p.addCurve(to: CGPoint(x: x(bellyHalf, -1), y: y(bellyY)),
               control1: CGPoint(x: x(0.45, -1), y: y(0.07)), control2: CGPoint(x: x(bellyHalf, -1), y: y(0.15)))
    p.addCurve(to: CGPoint(x: x(baseHalf, -1), y: y(1)),
               control1: CGPoint(x: x(bellyHalf, -1), y: y(0.42)), control2: CGPoint(x: x(0.32, -1), y: y(0.64)))
    p.addLine(to: CGPoint(x: x(baseHalf, 1), y: y(1)))
    p.addCurve(to: CGPoint(x: x(bellyHalf, 1), y: y(bellyY)),
               control1: CGPoint(x: x(0.32, 1), y: y(0.64)), control2: CGPoint(x: x(bellyHalf, 1), y: y(0.42)))
    p.addCurve(to: CGPoint(x: x(rimHalf, 1), y: y(0)),
               control1: CGPoint(x: x(bellyHalf, 1), y: y(0.15)), control2: CGPoint(x: x(0.45, 1), y: y(0.07)))
    p.closeSubpath()
    return p
}

func linear(_ context: CGContext, _ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func draw(_ palette: Palette) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Top-left origin, like SwiftUI.
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: 1, y: -1)
    let s = CGFloat(size)

    // Background with a soft warm glow behind the glass.
    context.setFillColor(palette.background)
    context.fill(CGRect(x: 0, y: 0, width: s, height: s))
    let glow = CGGradient(colorsSpace: space, colors: [palette.glow, palette.background] as CFArray, locations: [0, 1])!
    context.drawRadialGradient(glow, startCenter: CGPoint(x: s / 2, y: s * 0.46), startRadius: 0,
                               endCenter: CGPoint(x: s / 2, y: s * 0.46), endRadius: s * 0.5, options: [])

    // The glass: 70% of the icon's height, centred.
    let h = s * 0.70
    let w = h * 0.56
    let outlineWidth = w * 0.02
    let frame = CGRect(x: (s - w) / 2, y: (s - h) / 2 + s * 0.01, width: w, height: h)
    let glass = tulip(in: frame.insetBy(dx: outlineWidth / 2, dy: outlineWidth / 2))

    let headTop = frame.minY + 0.05 * h
    let split = frame.minY + 0.40 * h
    let bottom = frame.minY + 0.93 * h

    context.saveGState()
    context.addPath(glass)
    context.clip()
    context.saveGState()
    context.clip(to: CGRect(x: frame.minX, y: headTop, width: w, height: split - headTop))
    linear(context, [palette.headTop, palette.headBottom], from: CGPoint(x: 0, y: headTop), to: CGPoint(x: 0, y: split))
    context.restoreGState()
    context.saveGState()
    context.clip(to: CGRect(x: frame.minX, y: split, width: w, height: bottom - split))
    linear(context, [palette.stoutEdge, palette.stoutMiddle, palette.stoutMiddle, palette.stoutEdge],
           from: CGPoint(x: frame.minX, y: 0), to: CGPoint(x: frame.maxX, y: 0))
    context.restoreGState()
    context.setFillColor(palette.glassBase)
    context.fill(CGRect(x: frame.minX, y: bottom, width: w, height: frame.maxY - bottom))
    let highlight = CGMutablePath()
    highlight.move(to: CGPoint(x: frame.midX - w * 0.36, y: frame.minY + h * 0.12))
    highlight.addQuadCurve(to: CGPoint(x: frame.midX - w * 0.22, y: frame.minY + h * 0.84),
                           control: CGPoint(x: frame.midX - w * 0.42, y: frame.minY + h * 0.42))
    context.addPath(highlight)
    context.setStrokeColor(palette.highlight)
    context.setLineWidth(w * 0.05)
    context.setLineCap(.round)
    context.strokePath()
    context.restoreGState()

    context.addPath(glass)
    context.setStrokeColor(palette.outline)
    context.setLineWidth(outlineWidth)
    context.strokePath()

    // The thin gold line where the split should be.
    context.setStrokeColor(palette.line)
    context.setLineWidth(w * 0.025)
    context.setLineCap(.butt)
    context.move(to: CGPoint(x: frame.minX - w * 0.08, y: split))
    context.addLine(to: CGPoint(x: frame.maxX + w * 0.08, y: split))
    context.strokePath()

    return context.makeImage()!
}

func write(_ image: CGImage, to name: String) {
    let url = outputDirectory.appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't write \(url.path)") }
    print("Wrote \(url.path)")
}

write(draw(.standard), to: "AppIcon.png")
write(draw(.standard), to: "AppIcon-Dark.png")
write(draw(.tinted), to: "AppIcon-Tinted.png")

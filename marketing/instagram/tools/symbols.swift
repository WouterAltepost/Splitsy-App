// Renders the SF Symbols the posts use to PNGs in assets/symbols/ (foam and gold variants).
//   swift marketing/instagram/tools/symbols.swift marketing/instagram/assets/symbols
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let names = ["checkmark.seal.fill", "target", "flame.fill", "map.fill", "crown.fill",
             "sun.max.fill", "soccerball", "fork.knife", "music.note", "star.fill", "trophy.fill", "bolt.fill", "camera.viewfinder"]
let colors: [String: NSColor] = [
    "foam": NSColor(srgbRed: 0xF3/255, green: 0xE9/255, blue: 0xD7/255, alpha: 1),
    "gold": NSColor(srgbRed: 0xC9/255, green: 0xA2/255, blue: 0x4B/255, alpha: 1),
    "stout": NSColor(srgbRed: 0x0E/255, green: 0x0C/255, blue: 0x0A/255, alpha: 1),
]
for name in names {
    for (colorName, color) in colors {
        let config = NSImage.SymbolConfiguration(pointSize: 160, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else {
            print("missing \(name)"); continue
        }
        let size = symbol.size
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        symbol.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let file = out.appendingPathComponent("\(name)-\(colorName).png")
        try! rep.representation(using: .png, properties: [:])!.write(to: file)
    }
}
print("done")

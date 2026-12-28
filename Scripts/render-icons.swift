// Run from the repository root during packaging. The SVGs are the editable originals.
import AppKit

enum IconError: Error { case unreadable(String), rendering(Int) }

func draw(_ image: NSImage, edge: Int, to output: URL) throws {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: edge, pixelsHigh: edge,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw IconError.rendering(edge) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    image.draw(in: NSRect(x: 0, y: 0, width: edge, height: edge))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw IconError.rendering(edge) }
    try data.write(to: output)
}

func asset(_ name: String) throws -> NSImage {
    let path = "Resources/Design/\(name).svg"
    guard let image = NSImage(contentsOfFile: path) else { throw IconError.unreadable(path) }
    return image
}

guard CommandLine.arguments.count == 2 else {
    print("Usage: swift Scripts/render-icons.swift <staging-directory>")
    exit(2)
}
let stage = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let set = stage.appendingPathComponent("InkVoice.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
let icon = try asset("InkVoice")
let menu = try asset("InkVoiceTemplate")
for scale in 1...2 {
    let suffix = scale == 1 ? "" : "@2x"
    for size in [16, 32, 128, 256, 512] {
        let name = "icon_\(size)x\(size)\(suffix).png"
        try draw(icon, edge: size * scale, to: set.appendingPathComponent(name))
    }
    try draw(menu, edge: 20 * scale, to: stage.appendingPathComponent("InkVoiceTemplate\(suffix).png"))
}

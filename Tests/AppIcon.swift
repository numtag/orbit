import AppKit

let app = NSApplication.shared
let screen = NSScreen.main!
print("Runner display", screen.frame, screen.visibleFrame, app.effectiveAppearance)
let image = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1])
let size = NSSize(width: 512, height: 512)
image.size = size
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
app.effectiveAppearance.performAsCurrentDrawingAppearance {
    image.draw(in: NSRect(origin: .zero, size: size))
}
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))

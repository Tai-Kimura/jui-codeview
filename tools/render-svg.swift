import AppKit
// render-svg IN.svg OUT.png SIZE — the SVG drawn by AppKit's own SVG reader (as the app icon is) at SIZE × SIZE px
let a = CommandLine.arguments
guard a.count == 4, let n = Int(a[3]), n > 0, let src = NSImage(contentsOfFile: a[1]) else {
    FileHandle.standardError.write("usage: render-svg IN.svg OUT.png SIZE\n".data(using: .utf8)!); exit(1)
}
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                           isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: n, height: n)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high
NSColor.clear.setFill(); NSRect(x: 0, y: 0, width: n, height: n).fill(using: .copy)
src.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))

import AppKit
let target = CommandLine.arguments[1]
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
NSColor(calibratedRed: 0.31, green: 0.40, blue: 0.32, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 38, y: 38, width: 948, height: 948), xRadius: 216, yRadius: 216).fill()
NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.91, alpha: 1).setFill()
let paper = NSBezierPath(roundedRect: NSRect(x: 253, y: 215, width: 518, height: 600), xRadius: 34, yRadius: 34)
paper.fill()
NSColor(calibratedRed: 0.83, green: 0.84, blue: 0.77, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 286, y: 187, width: 452, height: 13), xRadius: 6, yRadius: 6).fill()
let style = NSMutableParagraphStyle(); style.alignment = .center
let text: NSString = "“"
text.draw(in: NSRect(x: 278, y: 322, width: 468, height: 490), withAttributes: [.font: NSFont(name: "Georgia-Bold", size: 430)!, .foregroundColor: NSColor(calibratedRed: 0.31, green: 0.40, blue: 0.32, alpha: 1), .paragraphStyle: style])
NSColor(calibratedRed: 0.75, green: 0.77, blue: 0.69, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 349, y: 319, width: 326, height: 12), xRadius: 6, yRadius: 6).fill()
image.unlockFocus()
let folder = URL(fileURLWithPath: target)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
func bigEndian(_ value: Int) -> Data {
    var number = UInt32(value).bigEndian
    return withUnsafeBytes(of: &number) { Data($0) }
}
var payload = Data()
for (tag, file) in [("icp4", "icon_16x16.png"), ("icp5", "icon_32x32.png"), ("icp6", "icon_32x32@2x.png"), ("ic07", "icon_128x128.png"), ("ic08", "icon_256x256.png"), ("ic09", "icon_512x512.png"), ("ic10", "icon_512x512@2x.png")] {
    let png = try Data(contentsOf: folder.appendingPathComponent(file))
    payload.append(Data(tag.utf8)); payload.append(bigEndian(png.count + 8)); payload.append(png)
}
var icns = Data("icns".utf8); icns.append(bigEndian(payload.count + 8)); icns.append(payload)
try icns.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))

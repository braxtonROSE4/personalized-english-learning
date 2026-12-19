import AppKit

let rep = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
NSImage(contentsOfFile: "../resources/study-sky.png")!.draw(
  in: NSRect(x: -256, y: 0, width: 1536, height: 1024))
let blue = NSColor(srgbRed: 0.035, green: 0.24, blue: 0.37, alpha: 1)
let paper = NSColor(srgbRed: 1, green: 0.975, blue: 0.865, alpha: 1)
for s: Double in [-1, 1] {
  func p(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: 512 + s * x, y: y) }
  let path = NSBezierPath()
  path.move(to: p(0, 690))
  path.curve(to: p(315, 738), controlPoint1: p(83, 748), controlPoint2: p(206, 773))
  path.line(to: p(315, 282))
  path.curve(to: p(0, 234), controlPoint1: p(206, 317), controlPoint2: p(83, 292))
  path.close()
  path.lineJoinStyle = .round
  path.lineWidth = 24
  paper.setFill()
  path.fill()
  blue.setStroke()
  path.stroke()
}
for y: Double in [575, 475] {
  let stroke = NSBezierPath()
  stroke.move(to: NSPoint(x: 640, y: y))
  stroke.line(to: NSPoint(x: 730, y: y + 25))
  stroke.lineWidth = 27
  stroke.lineCapStyle = .round
  stroke.stroke()
}
try rep.representation(using: .png, properties: [:])!.write(
  to: URL(fileURLWithPath: "Assets.xcassets/AppIcon.appiconset/Book.png"))

// Draws Cassini's app icon: Saturn with its ring (and the Cassini division) in a soft dusk sky.
// Usage: swift Scripts/make-icon.swift Resources/AppIcon-1024.png
// `make icon` turns it into Resources/AppIcon.icns.
import AppKit
import CoreGraphics

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func gradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { rgb($0.0, $0.2) } as CFArray,
               locations: stops.map(\.1))!
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

// macOS icon grid: an 824 pt body centred in 1024, continuous-corner radius ≈ 185.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Soft shadow under the tile, like Apple's icons.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0x2A2350, 0.28))
ctx.addPath(squircle)
ctx.setFillColor(rgb(0xB9C2F2))
ctx.fillPath()
ctx.restoreGState()

// Dusk sky: periwinkle at the top, blush, then warm peach at the horizon.
ctx.saveGState()
ctx.addPath(squircle)
ctx.clip()
ctx.drawLinearGradient(gradient([(0xFBD9C0, 0, 1), (0xF2C2D6, 0.42, 1), (0xB7BEF3, 0.78, 1), (0x8E98E6, 1, 1)]),
                       start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
// A warm glow behind the planet.
ctx.drawRadialGradient(gradient([(0xFFF3E6, 0, 0.75), (0xFFE9DA, 0.45, 0.25), (0xFFE9DA, 1, 0)]),
                       startCenter: CGPoint(x: 512, y: 500), startRadius: 0, endCenter: CGPoint(x: 512, y: 500), endRadius: 430,
                       options: [])

// Stars: soft dots, one four-point sparkle.
func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ a: CGFloat) {
    ctx.drawRadialGradient(gradient([(0xFFFFFF, 0, a), (0xFFFFFF, 0.35, a * 0.55), (0xFFFFFF, 1, 0)]),
                           startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
}
for (x, y, r, a) in [(250.0, 800.0, 16.0, 0.95), (372, 862, 9, 0.8), (690, 836, 12, 0.85), (812, 730, 8, 0.75),
                     (205, 640, 7, 0.7), (835, 560, 10, 0.6), (300, 300, 6, 0.45), (770, 270, 7, 0.4)] {
    dot(CGFloat(x), CGFloat(y), CGFloat(r) * 2.2, CGFloat(a))
}
func sparkle(_ c: CGPoint, _ r: CGFloat) {
    let p = CGMutablePath()
    let w = r * 0.16
    p.move(to: CGPoint(x: c.x, y: c.y + r))
    p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + w, y: c.y + w))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x + w, y: c.y - w))
    p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - w, y: c.y - w))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x - w, y: c.y + w))
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: rgb(0xFFFFFF, 0.9))
    ctx.addPath(p)
    ctx.setFillColor(rgb(0xFFFFFF, 0.97))
    ctx.fillPath()
    ctx.restoreGState()
}
sparkle(CGPoint(x: 745, y: 795), 46)

// Saturn.
let center = CGPoint(x: 512, y: 488)
let planetR: CGFloat = 178
let tilt: CGFloat = -0.36   // ring tilt, radians

/// The ring as an even-odd band between two ellipses (in the ring's own, rotated frame).
func ringBand(_ outer: CGSize, _ inner: CGSize) -> CGPath {
    let p = CGMutablePath()
    p.addEllipse(in: CGRect(x: -outer.width, y: -outer.height, width: outer.width * 2, height: outer.height * 2))
    p.addEllipse(in: CGRect(x: -inner.width, y: -inner.height, width: inner.width * 2, height: inner.height * 2))
    return p
}

func drawRing(front: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: tilt)
    // Behind the planet = the upper half of the ellipse; in front = the lower half.
    ctx.clip(to: front ? CGRect(x: -600, y: -600, width: 1200, height: 600) : CGRect(x: -600, y: 0, width: 1200, height: 600))
    let bands: [(CGSize, CGSize, UInt32, UInt32, CGFloat)] = [
        (CGSize(width: 372, height: 92), CGSize(width: 318, height: 76), 0xFFF6EE, 0xE9D7F2, 0.92),  // A ring
        (CGSize(width: 306, height: 72), CGSize(width: 236, height: 52), 0xFFFFFF, 0xF4DCE6, 0.97),  // B ring (brightest)
        (CGSize(width: 232, height: 51), CGSize(width: 214, height: 45), 0xF6E3EC, 0xE3D4F0, 0.55),  // faint C ring
    ]
    for (o, i, top, bottom, a) in bands {
        ctx.saveGState()
        ctx.addPath(ringBand(o, i))
        ctx.clip(using: .evenOdd)
        ctx.drawLinearGradient(gradient([(top, 0, a), (bottom, 1, a)]), start: CGPoint(x: -o.width, y: 0),
                               end: CGPoint(x: o.width, y: 0), options: [])
        ctx.restoreGState()
    }
    // The Cassini division: the dark gap between the A and B rings (the space between 318 and 306 shows the sky).
    ctx.restoreGState()
}

drawRing(front: false)

// Planet body with a soft shadow.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 40, color: rgb(0x6B4E8C, 0.35))
ctx.addEllipse(in: CGRect(x: center.x - planetR, y: center.y - planetR, width: planetR * 2, height: planetR * 2))
ctx.setFillColor(rgb(0xF3B994))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addEllipse(in: CGRect(x: center.x - planetR, y: center.y - planetR, width: planetR * 2, height: planetR * 2))
ctx.clip()
// Light from the upper left: cream → apricot → dusty rose.
ctx.drawRadialGradient(gradient([(0xFFF5E4, 0, 1), (0xFAD0A8, 0.38, 1), (0xE9A48E, 0.75, 1), (0xC98AA4, 1, 1)]),
                       startCenter: CGPoint(x: center.x - 70, y: center.y + 80), startRadius: 0,
                       endCenter: CGPoint(x: center.x + 20, y: center.y - 20), endRadius: planetR * 1.25,
                       options: [.drawsAfterEndLocation])
// Soft cloud bands following the ring's tilt.
ctx.translateBy(x: center.x, y: center.y)
ctx.rotate(by: tilt)
for (y, h, a) in [(46.0, 22.0, 0.18), (-8, 16, 0.14), (-64, 26, 0.16), (100, 14, 0.12)] {
    ctx.setFillColor(rgb(0xFFFFFF, CGFloat(a)))
    ctx.fill(CGRect(x: -planetR, y: CGFloat(y), width: planetR * 2, height: CGFloat(h)))
}
// The ring's shadow across the planet, just below the equator.
ctx.setFillColor(rgb(0x8A6A9E, 0.22))
ctx.fill(CGRect(x: -planetR, y: -planetR * 0.34, width: planetR * 2, height: 18))
ctx.restoreGState()

drawRing(front: true)
ctx.restoreGState()

// A hairline highlight on the tile edge.
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(rgb(0xFFFFFF, 0.35))
ctx.setLineWidth(3)
ctx.strokePath()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")

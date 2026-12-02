// Made-up "photos" (generated landscapes in one day folder) so the app can be tried without a camera or a card.
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

enum DemoLibrary {
    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cassini/Demo", isDirectory: true)
    }

    /// Creates (once) `Demo/2026-12-01/DSCF0001.JPG` … and returns the root.
    static func make(at root: URL = DemoLibrary.root) throws -> URL {
        let day = root.appendingPathComponent("2026-12-01", isDirectory: true)
        let fm = FileManager.default
        if let existing = try? fm.contentsOfDirectory(atPath: day.path), existing.contains(where: { $0.hasSuffix(".JPG") }) { return root }
        try fm.createDirectory(at: day, withIntermediateDirectories: true)
        let ctx = CIContext()
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let scenes: [(sky: CIColor, ground: CIColor, sun: CIColor, sunAt: CGPoint)] = [
            (.init(red: 0.35, green: 0.6, blue: 0.95), .init(red: 0.25, green: 0.45, blue: 0.2), .init(red: 1, green: 0.95, blue: 0.7), .init(x: 0.7, y: 0.78)),
            (.init(red: 0.95, green: 0.55, blue: 0.3), .init(red: 0.2, green: 0.15, blue: 0.2), .init(red: 1, green: 0.8, blue: 0.4), .init(x: 0.3, y: 0.45)),
            (.init(red: 0.55, green: 0.7, blue: 0.85), .init(red: 0.6, green: 0.55, blue: 0.45), .init(red: 1, green: 1, blue: 0.9), .init(x: 0.5, y: 0.85)),
            (.init(red: 0.15, green: 0.2, blue: 0.4), .init(red: 0.1, green: 0.12, blue: 0.15), .init(red: 0.95, green: 0.9, blue: 0.75), .init(x: 0.8, y: 0.7)),
            (.init(red: 0.8, green: 0.85, blue: 0.9), .init(red: 0.3, green: 0.5, blue: 0.55), .init(red: 1, green: 0.98, blue: 0.9), .init(x: 0.2, y: 0.8)),
            (.init(red: 0.98, green: 0.7, blue: 0.75), .init(red: 0.45, green: 0.3, blue: 0.25), .init(red: 1, green: 0.85, blue: 0.6), .init(x: 0.6, y: 0.5)),
            (.init(red: 0.4, green: 0.75, blue: 0.7), .init(red: 0.7, green: 0.65, blue: 0.3), .init(red: 1, green: 1, blue: 0.8), .init(x: 0.45, y: 0.75)),
            (.init(red: 0.5, green: 0.5, blue: 0.55), .init(red: 0.35, green: 0.35, blue: 0.3), .init(red: 0.9, green: 0.9, blue: 0.9), .init(x: 0.25, y: 0.6)),
        ]
        let w: CGFloat = 3000, h: CGFloat = 2000
        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        for (i, s) in scenes.enumerated() {
            let sky = CIFilter.linearGradient()
            sky.point0 = CGPoint(x: 0, y: h); sky.color0 = s.sky
            sky.point1 = CGPoint(x: 0, y: h * 0.4); sky.color1 = CIColor(red: min(1, s.sky.red + 0.3), green: min(1, s.sky.green + 0.25), blue: min(1, s.sky.blue + 0.1))
            let sun = CIFilter.radialGradient()
            sun.center = CGPoint(x: s.sunAt.x * w, y: s.sunAt.y * h); sun.radius0 = 60; sun.radius1 = 420
            sun.color0 = s.sun; sun.color1 = CIColor(red: s.sun.red, green: s.sun.green, blue: s.sun.blue, alpha: 0)
            let ground = CIFilter.linearGradient()
            ground.point0 = CGPoint(x: 0, y: h * 0.38); ground.color0 = s.ground
            ground.point1 = CGPoint(x: 0, y: 0); ground.color1 = CIColor(red: s.ground.red * 0.4, green: s.ground.green * 0.4, blue: s.ground.blue * 0.4)
            // Rolling hills: a horizon mask from a stretched sine-ish gradient.
            let hills = CIFilter.linearGradient()
            hills.point0 = CGPoint(x: 0, y: h * (0.36 + 0.04 * CGFloat(i % 3))); hills.color0 = .white
            hills.point1 = CGPoint(x: 0, y: h * (0.40 + 0.04 * CGFloat(i % 3))); hills.color1 = .black
            let mask = hills.outputImage!.applyingFilter("CITwirlDistortion", parameters: [
                kCIInputCenterKey: CIVector(x: w * (0.3 + 0.1 * CGFloat(i % 4)), y: h * 0.38), kCIInputRadiusKey: 1400, kCIInputAngleKey: 0.6,
            ])
            let top = sun.outputImage!.composited(over: sky.outputImage!)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = ground.outputImage!; blend.backgroundImage = top; blend.maskImage = mask
            let noise = CIFilter.randomGenerator().outputImage!.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.04, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.04, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0.04, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: -0.02, y: -0.02, z: -0.02, w: 0),
            ])
            let image = blend.outputImage!.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: noise]).cropped(to: extent)
            let url = day.appendingPathComponent(String(format: "DSCF%04d.JPG", 1001 + i))
            try ctx.writeJPEGRepresentation(of: image, to: url, colorSpace: cs, options: [:])
        }
        return root
    }
}

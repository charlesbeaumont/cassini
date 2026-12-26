// No camera: pretend C1–C7 and a rough Core Image stand-in for each film simulation, applied to the camera JPEG.
// It only exists to build and try the workflow. It is NOT Fuji color, and the UI says so.
import CoreImage
import CoreImage.CIFilterBuiltins
import FujiKit
import Foundation

actor SimulatedEngine: SlotEditor {
    nonisolated let kind = "simulated"
    private let context = CIContext()
    /// Feel of a real camera: previews ~0.5 s, full renders ~2 s.
    private let previewDelay: Duration
    private let fullDelay: Duration

    init(previewDelay: Duration = .milliseconds(450), fullDelay: Duration = .seconds(2)) {
        self.previewDelay = previewDelay
        self.fullDelay = fullDelay
    }

    static let slots: [Recipe] = [
        Recipe(name: "Street Chrome", filmSim: .classicChrome, grain: .weakSmall, colorChrome: .weak, whiteBalance: .daylight,
               wbShiftR: 2, wbShiftB: -3, dynamicRange: .dr200, highlight: -0.5, shadow: 1, color: 1, sharpness: -1, noiseReduction: -4),
        Recipe(name: "Kodachrome-ish", filmSim: .classicChrome, colorChrome: .strong, whiteBalance: .daylight,
               wbShiftR: 3, wbShiftB: -4, dynamicRange: .dr200, highlight: 0.5, shadow: 1, color: 2),
        Recipe(name: "Classic Neg", filmSim: .classicNeg, grain: .weakSmall, colorChrome: .strong, whiteBalance: .auto,
               wbShiftR: 1, wbShiftB: -2, dynamicRange: .dr400, highlight: -1, shadow: 0.5, color: 1),
        Recipe(name: "Reala Ace", filmSim: .realaAce, whiteBalance: .auto, dynamicRange: .dr200),
        Recipe(name: "Velvia Pop", filmSim: .velvia, whiteBalance: .daylight, highlight: 0.5, shadow: 0.5, color: 1),
        Recipe(name: "Acros Grit", filmSim: .acrosR, grain: .strongLarge, dynamicRange: .dr200, highlight: 1, shadow: 1.5, sharpness: 1),
        Recipe(name: "Nostalgic", filmSim: .nostalgicNeg, grain: .weakLarge, whiteBalance: .auto, wbShiftR: 2, wbShiftB: -1,
               highlight: -1, shadow: -0.5, color: 0),
    ]

    func connect() async throws -> [Look] {
        try await Task.sleep(for: .milliseconds(600))
        return held.map(Look.init(snapshot:))
    }

    // MARK: Pretend slots

    private var held: [SlotSnapshot] = slots.enumerated().map {
        SlotSnapshot(slot: $0.offset + 1, name: $0.element.cameraName, rawProps: SlotEncoder.presetProps(PresetValues(recipe: $0.element)).map { RawProp(id: $0.propID, bytes: $0.bytes) })
    }

    func readSlot(_ n: Int) async throws -> SlotSnapshot {
        try await Task.sleep(for: previewDelay)
        return held[n - 1]
    }
    func writeSlot(_ s: SlotSnapshot) async throws { held[s.slot - 1] = s }

    func render(_ photo: Photo, settings: RenderSettings, full: Bool) async throws -> Data {
        try await Task.sleep(for: full ? fullDelay : previewDelay)
        guard var image = original(photo) else { throw EngineError.unreadable(photo.stem) }
        if !full {
            let longEdge = max(image.extent.width, image.extent.height)
            if longEdge > 1600 {
                let s = 1600 / longEdge
                image = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
            }
        }
        image = Self.apply(settings, to: image)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let data = context.jpegRepresentation(of: image, colorSpace: cs,
                                                     options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.9])
        else { throw EngineError.unreadable(photo.stem) }
        return data
    }

    func disconnect() async {}

    /// The photo as first seen: its JPEG on disk gets replaced by the render, which must not be rendered again.
    private var originals: [String: CIImage] = [:]

    private func original(_ photo: Photo) -> CIImage? {
        if let o = originals[photo.id] { return o }
        guard let data = photo.jpeg.flatMap({ try? Data(contentsOf: $0) }) ?? photo.raf.flatMap(RAFPreview.jpeg) else { return nil }
        let img = CIImage(data: data, options: [.applyOrientationProperty: true])
        originals[photo.id] = img
        return img
    }

    // MARK: The stand-in "film simulations"

    private static func apply(_ s: RenderSettings, to input: CIImage) -> CIImage {
        var img = input
        if let ev = s.exposure, ev != 0 {
            let f = CIFilter.exposureAdjust(); f.inputImage = img; f.ev = Float(ev); img = f.outputImage ?? img
        }
        let (sat, contrast, warmth) = character(s.filmSim)
        let colorBoost = Float(s.color ?? 0) * 0.07
        let cc = CIFilter.colorControls()
        cc.inputImage = img
        cc.saturation = max(0, sat + colorBoost)
        cc.contrast = contrast
        img = cc.outputImage ?? img

        // Highlight/shadow tone: camera −2…+4, positive = harder. CI: highlightAmount 1 = unchanged, lower = softer
        // highlights; shadowAmount > 0 lifts shadows. Harder highlights have no CI equivalent here, so they're ignored.
        if s.highlight != nil || s.shadow != nil {
            let hs = CIFilter.highlightShadowAdjust()
            hs.inputImage = img
            hs.highlightAmount = Float(1 - max(0, -(s.highlight ?? 0)) * 0.2)
            hs.shadowAmount = Float(-(s.shadow ?? 0) * 0.15)
            img = hs.outputImage ?? img
        }

        // White balance shift (R/B −9…+9) and the sim's own warmth, as a temperature/tint nudge.
        let shift = Float((s.wbShiftR ?? 0) - (s.wbShiftB ?? 0)) * 120 + warmth
        if shift != 0 {
            let t = CIFilter.temperatureAndTint()
            t.inputImage = img
            t.neutral = CIVector(x: 6500, y: 0)
            t.targetNeutral = CIVector(x: CGFloat(6500 + shift), y: 0)
            img = t.outputImage ?? img
        }

        if let sim = s.filmSim, sim.isMonochrome {
            let mono = CIFilter.photoEffectNoir(); mono.inputImage = img; img = mono.outputImage ?? img
        } else if s.filmSim == .sepia {
            let sep = CIFilter.sepiaTone(); sep.inputImage = img; sep.intensity = 0.9; img = sep.outputImage ?? img
        }
        return img.cropped(to: input.extent)
    }

    /// (saturation, contrast, warmth in kelvin-ish units) — eyeballed, not measured.
    private static func character(_ sim: FilmSimulation?) -> (Float, Float, Float) {
        switch sim {
        case nil, .provia?: (1.0, 1.0, 0)
        case .velvia?: (1.35, 1.1, 0)
        case .astia?: (1.05, 0.95, 100)
        case .classicChrome?: (0.72, 1.08, -150)
        case .realaAce?: (1.0, 1.04, 0)
        case .proNegHi?: (0.95, 1.08, 0)
        case .proNegStd?: (0.9, 0.95, 0)
        case .classicNeg?: (0.82, 1.15, -250)
        case .nostalgicNeg?: (0.9, 1.0, 500)
        case .eterna?: (0.7, 0.85, 0)
        case .eternaBleachBypass?: (0.4, 1.3, 0)
        case .sepia?: (1.0, 1.0, 0)
        case .some: (1.0, 1.15, 0)   // monochrome family; saturation handled by the mono filter
        }
    }
}

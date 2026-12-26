// The real camera. Rendering verified on an X100VI fw 1.31 with the fuji CLI (same calls); built from FujiKit:
//   FujiCamera.readAll()            C1–C7 (what `fuji show` does)
//   FujiRawConverter.loadRaf/render in-camera RAW conversion (what `fuji rawconv` does)
// Both share one USBCamera; opening it twice is a no-op, so one PTP session serves both.
// Camera must be in MENU → NETWORK/USB SETTING → CONNECTION MODE → USB RAW CONV./BACKUP RESTORE.
import FujiKit
import Foundation

actor CameraEngine: CameraDriver, SlotEditor {
    nonisolated let kind = "camera"
    /// The app's only connection to the camera. Import (card reader mode) uses it too: two ImageCaptureCore browsers
    /// fight over the camera's single delegate after a mode switch and stall each other for minutes.
    nonisolated let transport: USBCamera
    @MainActor var link: any CameraPresence { transport }
    private let camera: FujiCamera
    private let converter: FujiRawConverter
    /// The photo whose RAF is in the camera right now (loadRaf is ~2–4 s; skip it when it's already there).
    private var loadedID: String?

    @MainActor
    init(log: @escaping @Sendable (String) -> Void = { _ in }) {
        let t = USBCamera()
        transport = t
        camera = FujiCamera(transport: t, log: log)
        converter = FujiRawConverter(transport: t, log: log)
    }

    func connect() async throws -> [Look] {
        guard case .develop(let looks) = try await identify() else { throw CameraError.needsUSBMode("not in USB RAW CONV.") }
        return looks
    }

    /// Takes 0.2 s plus reading C1–C7 (X100VI fw 1.31). Unless the camera can render, the USB session is closed again: one
    /// left open (e.g. in USB CARD READER mode) blocks the import's card listing until it times out.
    func identify() async throws -> CameraMode {
        // A camera that was unplugged or switched off has forgotten the RAF it had.
        loadedID = nil
        // The camera answers without waiting for macOS to list its card, which can take many seconds.
        await setCatalogTimeout(.zero)
        do {
            try await transport.open(timeout: .seconds(1))
            let reply = try await transport.command(PTP.Op.getDeviceInfo)
            let info = try PTPDeviceInfo(parsing: reply.data)
            let r = try await transport.command(PTP.Op.getDevicePropValue, [UInt32(FujiProp.usbMode)])
            let mode = r.isOK && r.data.count >= 2 ? Int(r.data[r.data.startIndex]) | Int(r.data[r.data.startIndex + 1]) << 8 : nil
            USBCamera.log.info("mode \(mode ?? -1, privacy: .public), \(info.properties.count, privacy: .public) properties, slots \(info.properties.contains(FujiProp.slot), privacy: .public)")
            if let mode, mode != 6, let name = [5: "Tether Shooting", 8: "Webcam"][mode] {
                await transport.close()
                return .other(name)
            }
            guard info.properties.contains(FujiProp.slot) else {
                await transport.close()
                return .cardReader
            }
            try await camera.connect(timeout: .seconds(1))
            _ = try await converter.connect(timeout: .seconds(1))
            return .develop(try await camera.readAll().map(Look.init(snapshot:)))
        } catch {
            await transport.close()
            throw error
        }
    }

    func openCard() async throws -> any PhotoSource {
        loadedID = nil
        await setCatalogTimeout(.seconds(15))
        try await transport.open(timeout: .seconds(20))
        // Raw PTP over the shared connection (fuji import-usb --ptp): read-only by construction (ReadOnlyPTP).
        return PTPCardSource(transport: transport, layout: .standard, route: .usb)
    }

    @MainActor private func setCatalogTimeout(_ d: Duration) { transport.catalogTimeout = d }

    func render(_ photo: Photo, settings: RenderSettings, full: Bool) async throws -> Data {
        guard let raf = photo.raf else { throw EngineError.noRAF(photo.stem) }
        if loadedID != photo.id {
            loadedID = nil
            _ = try await converter.loadRaf(url: raf)
            loadedID = photo.id
        }
        // Measured on an X100VI fw 1.31 (2026-12-02), 83 MB RAF, upload 2.1 s once per photo:
        //   preview  start 0, full download   3888×2592 (S)   1.54 s   ← used: sharp enough for the preview pane
        //   (GetThumb                          640×480, bars   1.43 s   — barely faster and soft, so not used)
        //   full     start 1                  7728×5152 (L)   2.04 s   keeps the shot's own size/aspect from the RAF
        // Both use the full D185 map so white-balance changes apply the same way in preview and final file.
        let (result, _) = try await converter.render(settings, layout: .full, start: full ? .one : .zero, thumbnail: false)
        return result.data
    }

    // MARK: C1–C7

    func readSlot(_ n: Int) async throws -> SlotSnapshot { try await CameraSlots(camera: camera).read(n) }

    func writeSlot(_ s: SlotSnapshot) async throws {
        loadedID = nil
        try await CameraSlots(camera: camera).write(s)
    }

    func disconnect() async {
        loadedID = nil
        await converter.disconnect()
    }
}

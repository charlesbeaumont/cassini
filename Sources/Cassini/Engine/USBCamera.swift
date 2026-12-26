// The camera on USB, through ImageCaptureCore. Adapted from FujiKit's ImageCaptureTransport (MIT, Copyright (c) 2026
// Dial In contributors), itself after Th0rgal/fuji-bridge USBLink.swift (MIT, Copyright (c) 2026 Thomas Marchand).
// Cassini has its own because it needs to know the moment a camera arrives or leaves:
//   - `onChange` reports both.
//   - A command in progress when the camera leaves fails right away instead of at its timeout.
//   - A camera that comes back before macOS has reported the old one gone (a mode change) replaces it; FujiKit's
//     ignores it, and then no camera is ever found again.
//   - The wait for macOS's own list of the card is per `open`, because only some work needs it.
import FujiKit
import Foundation
@preconcurrency import ImageCaptureCore
import os

@MainActor
final class USBCamera: PTPTransport {
    nonisolated static let log = Logger(subsystem: "app.cassini", category: "camera")

    /// The longest to wait for macOS to finish listing the card after opening a session.
    var catalogTimeout: Duration = .seconds(15)
    private let commandTimeout: Duration = .seconds(10)

    /// A camera arrived or left.
    var onChange: (() -> Void)?
    /// Goes up with every camera that arrives, so a mode change shows even when it was too quick to see in between.
    private(set) var arrival = 0
    private(set) var productID: Int?
    var isPresent: Bool { camera != nil }

    private let browser = ICDeviceBrowser()
    private var proxy: Proxy?
    private var camera: ICCameraDevice?
    private var sessionOpen = false
    private var catalogReady = false
    private var transactionID: UInt32 = 0
    private let arrived = Waiters()
    private let catalogued = Waiters()
    /// Commands waiting for an answer, failed when the camera leaves.
    private var inFlight: [UUID: @Sendable (CameraError) -> Void] = [:]

    func startBrowsing() {
        guard proxy == nil else { return }
        let p = Proxy(owner: self)
        proxy = p
        browser.delegate = p
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue) ?? .camera
        browser.start()
    }

    // MARK: PTPTransport

    func open(timeout: Duration) async throws {
        startBrowsing()
        if camera == nil { _ = await arrived.wait(timeout) }
        guard let camera else { throw CameraError.noCamera }
        let mine = arrival
        if !sessionOpen {
            let t = ContinuousClock.now
            try await answer(within: .seconds(20), "opening the USB session") { (done: @escaping @Sendable (Result<Void, CameraError>) -> Void) in
                camera.requestOpenSession(options: [:]) { @Sendable error in
                    done(error.map { .failure(.transport("Couldn't open a USB session: \($0.localizedDescription)")) } ?? .success(()))
                }
            }
            guard mine == arrival, self.camera != nil else { throw CameraError.disconnected("the camera left") }
            sessionOpen = true
            Self.log.info("session open in \(String(describing: ContinuousClock.now - t), privacy: .public)")
        }
        if !catalogReady, catalogTimeout > .zero {
            let t = ContinuousClock.now
            let ready = await catalogued.wait(catalogTimeout)
            guard mine == arrival, self.camera != nil else { throw CameraError.disconnected("the camera left") }
            Self.log.info("macOS card list \(ready ? "ready" : "still loading", privacy: .public) after \(String(describing: ContinuousClock.now - t), privacy: .public)")
        }
    }

    func close() async {
        guard let camera, sessionOpen else { return }
        sessionOpen = false
        catalogReady = false
        try? await answer(within: .seconds(5), "closing the USB session") { (done: @escaping @Sendable (Result<Void, CameraError>) -> Void) in
            camera.requestCloseSession(options: [:]) { @Sendable _ in done(.success(())) }
        }
        Self.log.info("session closed")
    }

    func transact(_ operation: UInt16, params: [UInt32], dataOut: Data?, timeout: Duration?) async throws -> PTPResult {
        guard let camera else { throw CameraError.disconnected("the camera is unplugged") }
        guard sessionOpen else { throw CameraError.disconnected("no open session") }
        transactionID &+= 1
        let command = PTPContainer.command(operation, transactionID: transactionID, params: params).pack()
        let name = String(format: "PTP 0x%04X", operation)
        let (data, response) = try await answer(within: timeout ?? commandTimeout, name) { (done: @escaping @Sendable (Result<(Data, Data), CameraError>) -> Void) in
            camera.requestSendPTPCommand(command, outData: dataOut) { @Sendable (data: Data, response: Data, error: (any Error)?) in
                done(error.map { .failure(.transport("\(name) failed: \($0.localizedDescription)")) } ?? .success((data, response)))
            }
        }
        // The response container: code at bytes 6–7, up to five parameters after the 12-byte header.
        let r = [UInt8](response)
        guard r.count >= 8 else { return PTPResult(code: PTP.Response.ok, data: data, responseMissing: true) }
        let answers = stride(from: PTPContainer.headerSize, to: r.count - 3, by: 4).prefix(5).map { i in
            UInt32(r[i]) | UInt32(r[i + 1]) << 8 | UInt32(r[i + 2]) << 16 | UInt32(r[i + 3]) << 24
        }
        return PTPResult(code: UInt16(r[6]) | UInt16(r[7]) << 8, params: Array(answers), data: data)
    }

    /// Runs one ImageCaptureCore request and returns its answer, or fails at the time limit or when the camera leaves.
    private func answer<T: Sendable>(within limit: Duration, _ what: String,
                                     _ request: (@escaping @Sendable (Result<T, CameraError>) -> Void) -> Void) async throws -> T {
        let id = UUID()
        defer { inFlight[id] = nil }
        return try await withCheckedThrowingContinuation { cont in
            let once = Once()
            let done: @Sendable (Result<T, CameraError>) -> Void = { r in
                if once.claim() { cont.resume(with: r) }
            }
            inFlight[id] = { done(.failure($0)) }
            Task {
                try? await Task.sleep(for: limit)
                done(.failure(.timeout("\(what) after \(limit)")))
            }
            request(done)
        }
    }

    // MARK: Events

    fileprivate func added(_ device: ICDevice) {
        guard let found = device as? ICCameraDevice, Int(found.usbVendorID) == PTP.fujifilmVendorID, found !== camera else { return }
        if camera != nil { forget() }
        camera = found
        productID = Int(found.usbProductID)
        arrival += 1
        found.delegate = proxy
        Self.log.info("camera arrived, product 0x\(String(found.usbProductID, radix: 16), privacy: .public)")
        arrived.fire()
        onChange?()
    }

    fileprivate func removed(_ device: ICDevice) {
        guard let camera, device === camera else { return }
        forget()
        Self.log.info("camera left")
        onChange?()
    }

    private func forget() {
        camera = nil
        productID = nil
        sessionOpen = false
        catalogReady = false
        catalogued.fire()
        let waiting = inFlight
        inFlight = [:]
        for fail in waiting.values { fail(.disconnected("the camera left")) }
    }

    fileprivate func sessionClosed(_ device: ICDevice) {
        guard let camera, device === camera else { return }
        sessionOpen = false
        catalogReady = false
    }

    fileprivate func catalogComplete(_ device: ICDevice) {
        guard let camera, device === camera else { return }
        catalogReady = true
        catalogued.fire()
    }
}

/// Forwards ImageCaptureCore's callbacks, which can come on any thread, to the main actor.
private final class Proxy: NSObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate, @unchecked Sendable {
    private struct Box: @unchecked Sendable { let device: ICDevice }
    private weak var owner: USBCamera?
    init(owner: USBCamera) { self.owner = owner }

    private func hop(_ device: ICDevice, _ body: @escaping @MainActor (USBCamera, ICDevice) -> Void) {
        let box = Box(device: device), owner = owner
        // The main queue, not a Task: "left" and "arrived" must be handled in the order they came.
        DispatchQueue.main.async { MainActor.assumeIsolated { if let owner { body(owner, box.device) } } }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) { hop(device) { $0.added($1) } }
    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) { hop(device) { $0.removed($1) } }
    func didRemove(_ device: ICDevice) { hop(device) { $0.removed($1) } }
    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {}
    func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) { hop(device) { $0.sessionClosed($1) } }
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) { hop(device) { $0.catalogComplete($1) } }
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}

/// Lets one of several racing answers through.
private final class Once: Sendable {
    private let claimed = OSAllocatedUnfairLock(initialState: false)
    func claim() -> Bool { claimed.withLock { c in defer { c = true }; return !c } }
}

/// Waits for something to happen, with a time limit: true when it did.
@MainActor
private final class Waiters {
    private var waiting: [UUID: CheckedContinuation<Bool, Never>] = [:]

    func wait(_ limit: Duration) async -> Bool {
        let id = UUID()
        return await withCheckedContinuation { cont in
            waiting[id] = cont
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: limit)
                self?.waiting.removeValue(forKey: id)?.resume(returning: false)
            }
        }
    }

    func fire() {
        let all = waiting
        waiting = [:]
        for c in all.values { c.resume(returning: true) }
    }
}

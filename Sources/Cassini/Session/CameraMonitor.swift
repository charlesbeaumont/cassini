// Watches the camera for as long as the app runs. When one arrives (plugged in, switched on, or back in another mode)
// it finds out what it can do; when it leaves, the session hears about it at once. Nobody has to press Reconnect.
import AppKit
import FujiKit
import Foundation

/// What the monitor needs to know about the USB side.
@MainActor
protocol CameraPresence: AnyObject {
    var isPresent: Bool { get }
    /// Goes up with every camera that arrives.
    var arrival: Int { get }
    var onChange: (() -> Void)? { get set }
    func startBrowsing()
}

extension USBCamera: CameraPresence {}

@MainActor
final class CameraMonitor {
    enum Outcome {
        /// Ready to render: nothing to do until it leaves.
        case ready
        /// In a mode that can't render. A mode change makes the camera leave USB and come back (X100VI fw 1.31), so there's
        /// no need to keep asking; in USB CARD READER mode each time would keep it busy for about 7 seconds.
        case otherMode
        /// Didn't answer properly; try again soon.
        case unclear
        /// Stopped answering. Asking again makes it worse (FujiKit), so wait until it has been switched off and on.
        case hung
    }

    private let link: any CameraPresence
    /// Asks the camera what it is. `first` is the first try since it arrived.
    private let check: (_ first: Bool) async -> Outcome
    private let left: () -> Void
    private var task: Task<Void, Never>?
    private var run = 0
    private(set) var isPaused = false

    /// Seconds to wait before the 2nd, 3rd… try; the last one repeats.
    var retry: [Double] = [1, 2, 5, 10]

    init(link: any CameraPresence, check: @escaping (Bool) async -> Outcome, left: @escaping () -> Void) {
        self.link = link
        self.check = check
        self.left = left
        link.onChange = { [weak self] in self?.look() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func start() {
        link.startBrowsing()
        look()
    }

    /// The import has the camera to itself.
    func pause() {
        isPaused = true
        stop()
    }

    func resume() {
        isPaused = false
        look()
    }

    /// Stop asking until the camera has left and come back (or the user asks).
    func stop() {
        run += 1
        task?.cancel()
        task = nil
    }

    /// Looks at the camera now, and keeps at it until the answer is clear.
    func look() {
        guard !isPaused else { return }
        stop()
        guard link.isPresent else { left(); return }
        let mine = run
        task = Task { [weak self] in
            var tries = 0
            while let self, mine == run {
                let outcome = await check(tries == 0)
                guard mine == run else { return }
                let pause: Double
                switch outcome {
                case .ready, .otherMode, .hung: return
                case .unclear: pause = retry[min(tries, retry.count - 1)]
                }
                tries += 1
                try? await Task.sleep(for: .seconds(pause))
            }
        }
    }
}

// One camera command at a time, most urgent first. The X100VI wedges when commands overlap, so everything the app asks
// of the camera goes through here.
//   .control  connecting and letting go of the camera
//   .preview  the photo you're looking at (only the newest request is kept)
//   .sample   trying a recipe on a few photos (only the newest request is kept)
//   .full     kept photos being rendered full-size in the background
import Foundation

@MainActor
final class JobQueue {
    enum Priority: Int, Comparable {
        case control = 0, preview, sample, full
        static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    }

    private struct Job {
        let priority: Priority
        let run: @MainActor () async -> Void
    }

    private var jobs: [Job] = []
    private var running = false
    /// Background full renders waiting or running (for the header).
    private(set) var fullPending = 0
    var onChange: (() -> Void)?

    func enqueue(_ priority: Priority, _ run: @escaping @MainActor () async -> Void) {
        if priority == .preview || priority == .sample { jobs.removeAll { $0.priority == priority } }
        if priority == .full { fullPending += 1 }
        jobs.append(Job(priority: priority, run: run))
        onChange?()
        pump()
    }

    /// Runs `body` as soon as the job in progress is done, before anything else waiting, and returns its result.
    func perform<T: Sendable>(_ body: @escaping @MainActor () async -> T) async -> T {
        await withCheckedContinuation { cont in
            enqueue(.control) { cont.resume(returning: await body()) }
        }
    }

    private func pump() {
        guard !running else { return }
        guard let i = jobs.indices.min(by: { jobs[$0].priority < jobs[$1].priority || (jobs[$0].priority == jobs[$1].priority && $0 < $1) })
        else { return }
        let job = jobs.remove(at: i)
        running = true
        Task { @MainActor in
            await job.run()
            if job.priority == .full { fullPending -= 1 }
            running = false
            onChange?()
            pump()
        }
    }
}

import Foundation
import Observation
import SwiftUI
import Y2MTP

/// Progress of one long job. Worker threads call `begin`, `add` and `finish`; the UI reads the rest.
@Observable
final class Job: @unchecked Sendable {
    private(set) var title = ""
    private(set) var current = ""
    private(set) var done: Int64 = 0
    private(set) var total: Int64 = 0
    private(set) var items = 0
    private(set) var itemTotal = 0
    private(set) var rate = 0.0
    private(set) var running = false
    var cancelRequested: Bool { lock.withLock { stop } }

    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var stop = false
    @ObservationIgnored private var wDone: Int64 = 0
    @ObservationIgnored private var wWork: Int64 = 0
    @ObservationIgnored private var wItems = 0
    @ObservationIgnored private var wCurrent = ""
    @ObservationIgnored private var started = Date()
    @ObservationIgnored private var lastShown = Date.distantPast
    @ObservationIgnored private var speedLabel = true

    /// Call on the main thread.
    func begin(_ title: String, bytes: Int64, items: Int, showSpeed: Bool = true) {
        lock.withLock { stop = false; wDone = 0; wWork = 0; wItems = 0; wCurrent = ""; started = Date(); speedLabel = showSpeed }
        self.title = title; total = max(bytes, 1); itemTotal = items
        done = 0; self.items = 0; rate = 0; current = ""; running = true
    }
    func cancel() { lock.withLock { stop = true }; current = "Stopping after this song…" }
    func name(_ s: String) { lock.withLock { wCurrent = s }; show(force: true) }
    /// `real` is false for bytes that were skipped, so they do not inflate the speed.
    func add(_ n: Int64, real: Bool = true) { lock.withLock { wDone += n; if real { wWork += n } }; show(force: false) }
    func itemDone() { lock.withLock { wItems += 1 }; show(force: true) }
    /// Call on the main thread.
    func finish() { running = false }

    /// Runs one item worth `bytes`; `body` reports 0...1. Always ends at exactly `bytes`.
    func item<T>(_ name: String, bytes: Int64, _ body: (@escaping (Double) -> Void) throws -> T) rethrows -> T {
        self.name(name)
        var sent: Int64 = 0
        defer { add(bytes - sent, real: sent > 0); itemDone() }
        return try body { f in
            let v = Int64(min(max(f, 0), 1) * Double(bytes))
            if v > sent { self.add(v - sent); sent = v }
        }
    }

    private func show(force: Bool) {
        lock.lock()
        let now = Date()
        guard force || now.timeIntervalSince(lastShown) > 0.1 else { lock.unlock(); return }
        lastShown = now
        let (d, n, c, s) = (wDone, wItems, wCurrent, stop)
        let r = Double(wWork) / max(now.timeIntervalSince(started), 0.5)
        lock.unlock()
        DispatchQueue.main.async { self.done = d; self.items = n; self.rate = r; if !s { self.current = c } }
    }

    var fraction: Double { min(1, Double(done) / Double(max(total, 1))) }
    var timeLeft: String {
        guard rate > 0, done > 0 else { return "working out the time…" }
        let s = Int(Double(total - done) / rate)
        if s < 5 { return "almost done" }
        if s < 60 { return "about \(s) s left" }
        if s < 3600 { return "about \((s + 30) / 60) min left" }
        return "about \(s / 3600) h \((s % 3600) / 60) min left"
    }
    var detail: String {
        var p = ["\(items) of \(itemTotal)"]
        if speedLabel, rate > 0 { p.append("\(fmt(Int64(rate)))/s") }
        p.append(timeLeft)
        return p.joined(separator: " · ")
    }
}

struct JobBar: View {
    let job: Job
    var canStop = true
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(job.title).font(.callout.weight(.semibold))
                Text(job.current).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(job.detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if canStop { Button("Stop") { job.cancel() }.controlSize(.small).disabled(job.cancelRequested) }
            }
            ProgressView(value: job.fraction)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Opens the player and keeps going when the USB link drops. Device queue only.
enum Link {
    static var error: String { String(cString: y2_last_error()) }

    @discardableResult
    static func open(_ info: inout y2_info, tries: Int = 5) -> Int {
        var rc = Y2_NO_DEVICE
        for i in 0..<tries {
            if i > 0 { Thread.sleep(forTimeInterval: Double(i)) }
            Device.freeFromPTPCamera()
            rc = Int(y2_open(&info))
            if rc == Y2_OK { break }
        }
        return rc
    }

    /// Runs `body`; if the link dropped or a transfer failed, reopens and runs it again. `body` gets true on a rerun.
    static func retry(tries: Int = 4, _ body: (Bool) -> Int32) -> Int {
        var rc = Y2_LINK_LOST
        for i in 0..<tries {
            if i > 0 {
                NSLog("Y2Sync: link lost, reopening (%d)", i)
                var info = y2_info()
                guard open(&info) == Y2_OK else { return Y2_LINK_LOST }
            }
            rc = Int(body(i > 0))
            switch rc {
            case Y2_LINK_LOST: break
            // The link hiccuped but answers again. Every call cleans up after itself, so a fresh try is safe.
            case Y2_LOCAL_IO, Y2_UPLOAD_FAILED, Y2_VERIFY_FAILED where i < tries - 1: y2_close()
            default: return rc
            }
        }
        return rc
    }
}

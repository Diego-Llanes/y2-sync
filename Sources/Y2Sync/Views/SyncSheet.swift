import SwiftUI
import AppKit

struct SyncSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) var dismiss
    @AppStorage("verifySync") private var verify = true
    var s: Syncer { model.syncer }

    /// What was ticked when the sheet opened; albums get unticked once they are on the Y2.
    @State private var picked: [Album] = []
    var chosen: [Album] { picked.isEmpty ? model.chosen : picked }
    var songs: Int { chosen.reduce(0) { $0 + $1.tracks.count } }

    var body: some View {
        VStack(spacing: 16) {
            fan
            if s.running { running } else if s.finished { done } else { confirm }
        }
        .padding(24)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .interactiveDismissDisabled(s.running)
        .onAppear { picked = model.chosen }
    }

    // MARK: Pieces
    var fan: some View {
        let list = Array(chosen.prefix(4))
        return ZStack {
            if list.isEmpty {
                Image(systemName: "ipod").font(.system(size: 48, weight: .light)).foregroundStyle(.secondary)
            } else {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, a in
                    let k = Double(i) - Double(list.count - 1) / 2
                    Cover(album: a, corner: 6).frame(width: 84, height: 84)
                        .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                        .rotationEffect(.degrees(k * 7))
                        .offset(x: k * 38, y: abs(k) * 3)
                        .zIndex(Double(list.count) - abs(k))
                }
            }
        }
        .frame(height: list.isEmpty ? 56 : 100)
        .accessibilityHidden(true)
    }

    var confirm: some View {
        let applied = chosen.reduce(0) { $0 + $1.appliedCount }, pending = chosen.reduce(0) { $0 + $1.pendingCount }
        return VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 6) {
                Text("Add \(count(chosen.count, "album")) to your Y2?").font(.title2.weight(.bold))
                Text("\(count(songs, "song")), \(fmt(model.chosenBytes)). Music already on your Y2 is left alone.")
                    .foregroundStyle(.secondary)
                if applied > 0 { Text("\(count(applied, "tag fix")) will be included.").font(.callout).foregroundStyle(.secondary) }
                if pending > 0 {
                    Label("\(count(pending, "suggested fix")) not included.", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            Toggle("Check each song after adding it", isOn: $verify)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") { model.startSync() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(!model.idle || chosen.isEmpty)
            }
        }
    }

    var running: some View {
        let live = model.job.running
        let fraction = live ? model.job.fraction : Double(s.sent) / Double(max(songs, 1))
        let detail = live ? model.job.detail : "\(s.sent) of \(songs)"
        let current = live ? model.job.current : ""
        return VStack(alignment: .leading, spacing: 12) {
            Text("Adding to your Y2").font(.title2.weight(.bold)).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text(current.isEmpty ? "Getting ready…" : current).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                ProgressView(value: fraction)
                Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Text("Keep your Y2 plugged in.").font(.callout).foregroundStyle(.secondary)
            log
            HStack {
                Spacer()
                Button("Hide") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Stop") { s.job.cancel() }.disabled(model.job.cancelRequested)
            }
        }
    }

    var done: some View {
        let failed = s.log.filter { $0.ok == false }
        return VStack(alignment: .leading, spacing: 12) {
            Text(s.failed > 0 ? "Some songs weren't added" : "Added \(count(s.sent, "song")) to your Y2").font(.title2.weight(.bold)).frame(maxWidth: .infinity)
            if s.failed > 0 {
                Text("\(count(s.sent, "song")) added, \(s.failed) not.").foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(failed) { l in Text(l.text).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    }.padding(10)
                }
                .frame(maxHeight: 140)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            if s.skipped > 0 { Text("\(count(s.skipped, "song")) already on your Y2, left alone.").font(.callout).foregroundStyle(.secondary) }
            log
            HStack {
                Spacer()
                Button("Done") { s.finished = false; dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
    }

    @State private var showLog = false
    var log: some View {
        DisclosureGroup("Details", isExpanded: $showLog) {
            ScrollViewReader { proxy in
                List(s.log) { l in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: l.ok == true ? "checkmark" : l.ok == false ? "xmark" : "info.circle")
                            .font(.caption).foregroundStyle(l.ok == false ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).frame(width: 14)
                        Text(l.text).font(.caption).textSelection(.enabled)
                    }.id(l.id)
                }
                .listStyle(.plain)
                .frame(height: 180)
                .onChange(of: s.log.count) { if let last = s.log.last { proxy.scrollTo(last.id) } }
            }
        }
    }
}

struct ProblemSheet: View {
    let problem: AppModel.Problem
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 30)).foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 4) {
                    Text(problem.title).font(.title3.weight(.bold))
                    if !problem.note.isEmpty { Text(problem.note).foregroundStyle(.secondary) }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(problem.lines.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(10)
            }
            .frame(maxHeight: 220)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack {
                if let dir = problem.backupDir {
                    Button("Show Backups") { NSWorkspace.shared.activateFileViewerSelecting([dir]) }
                }
                Spacer()
                Button("OK") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

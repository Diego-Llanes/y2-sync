import SwiftUI

/// A floating bar with the progress of a long job.
struct JobBar: View {
    let job: Job
    var canStop = true
    /// Opens the full view of the job, if it has one.
    var show: (() -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(job.title).font(.callout.weight(.semibold))
                Text(job.current).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                Text(job.detail).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                if let show { Button("Show", action: show).controlSize(.small) }
                if canStop {
                    Button { job.cancel() } label: { Label("Stop", systemImage: "xmark.circle.fill") }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                        .disabled(job.cancelRequested).help("Stop after this song")
                }
            }
            ProgressView(value: job.fraction).controlSize(.small)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 720)
        .floating()
    }
}

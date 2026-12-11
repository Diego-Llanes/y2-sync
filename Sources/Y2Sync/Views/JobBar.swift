import SwiftUI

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

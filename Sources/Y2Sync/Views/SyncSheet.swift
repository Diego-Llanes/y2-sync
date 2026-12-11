import SwiftUI

struct SyncSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) var dismiss
    var body: some View { Button("Close") { dismiss() }.padding(60) }
}

struct ProblemSheet: View {
    let problem: AppModel.Problem
    @Environment(\.dismiss) var dismiss
    var body: some View { VStack { Text(problem.title); Button("OK") { dismiss() } }.padding(40) }
}

import SwiftUI

struct FixesPage: View { @Bindable var model: AppModel; var body: some View { Text("Fixes") } }
struct MissingCoversPage: View { @Bindable var model: AppModel; var body: some View { Text("Covers") } }
struct DuplicatesPage: View { @Bindable var model: AppModel; var body: some View { Text("Duplicates") } }
/// Suggested fixes of one album.
struct FixSheet: View { @Bindable var model: AppModel; @Bindable var album: Album; var body: some View { Text("Fixes") } }

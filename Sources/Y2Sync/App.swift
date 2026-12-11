import SwiftUI
import AppKit

struct Y2SyncApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    private var model: AppModel { .shared }

    var body: some Scene {
        Window("Y2 Sync", id: "main") { ContentView(model: model) }
            .defaultSize(width: 1180, height: 780)
            .windowToolbarStyle(.unified)
            .commands {
                SidebarCommands()
                CommandGroup(replacing: .newItem) {
                    AddButton(model: model, title: "Add Music from This Mac…").labelStyle(.titleOnly).keyboardShortcut("o")
                    RefreshButton(model: model, title: "Refresh Library").labelStyle(.titleOnly).keyboardShortcut("r")
                }
                CommandGroup(before: .sidebar) {
                    ForEach(Array(Page.library.enumerated()), id: \.element) { i, p in
                        Button(p.title) { model.go(p) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                    }
                    Button(Page.add.title) { model.go(.add) }.keyboardShortcut("4")
                    Divider()
                }
            }
        Settings { SettingsView(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        if !Demo.on { DeviceLibrary.sweep() }
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationWillTerminate(_ n: Notification) { if !Demo.on { DeviceLibrary.cleanUp() } }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Demo.on, AppModel.shared.job.running else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "Still working on your Y2"
        a.informativeText = "\(AppModel.shared.job.title). It's best to let it finish, or press Stop first."
        a.addButton(withTitle: "Keep Going"); a.addButton(withTitle: "Quit Anyway")
        return a.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

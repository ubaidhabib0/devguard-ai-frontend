// CI only. Keep the real Flutter debug window visible for live frame delivery.
import AppKit
import Foundation

let target = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    .resolvingSymlinksInPath().path
var observed: pid_t?
var active: Bool?
let deadline = Date().addingTimeInterval(15 * 60)
while Date() < deadline {
    if let app = NSWorkspace.shared.runningApplications.first(where: {
        $0.bundleURL?.resolvingSymlinksInPath().path == target
    }) {
        if observed != app.processIdentifier {
            observed = app.processIdentifier
            NSLog("DevGuard debug process found: %d", app.processIdentifier)
        }
        if active != app.isActive {
            active = app.isActive
            NSLog("DevGuard foreground: %@", app.isActive ? "yes" : "no")
        }
        if app.isHidden { app.unhide() }
        if !app.isActive { app.activate(options: [.activateIgnoringOtherApps]) }
    }
    // AppKit refreshes NSRunningApplication state on a run-loop turn.
    RunLoop.current.run(until: Date().addingTimeInterval(2))
}

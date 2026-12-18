import AppKit
import MotKit

// The same executable, started by the app to read pictures (no window, no icon, no access asked): see `RecognitionHelper`.
if CommandLine.arguments.dropFirst().first == "--recognizer" { RecognitionHelper.serve() }
// Measuring models on fixture sentences with the stored key (no window, nothing else started): see `AIEval`.
if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--ai-eval" {
    let (spec, out) = (URL(fileURLWithPath: CommandLine.arguments[2]), URL(fileURLWithPath: CommandLine.arguments[3]))
    Task.detached { exit(await AIEval.run(spec: spec, out: out)) }
    dispatchMain()
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
// An app like any other: in the Dock, with menus — unless its icon there is switched off in Settings (`DockIcon`). (The
// bundle says "no icon", so that a test instance, which stays that way, never shows in the Dock or takes the front; the
// app itself becomes a regular one here.)
// (MOT_REGULAR: a test of that form itself — the icon and menus — still never taking the front.)
let env = ProcessInfo.processInfo.environment
let isTestInstance = env["MOT_DEBUG_DIR"] != nil && env["MOT_REGULAR"] == nil
app.setActivationPolicy(isTestInstance ? .accessory : MainActor.assumeIsolated { DockIcon.policy })
if !isTestInstance { MainActor.assumeIsolated { delegate.buildMenus() } }
// (MOT_STATUS: a test of the menu bar's icon, without the rest.)
else if env["MOT_STATUS"] != nil { MainActor.assumeIsolated { delegate.buildStatusItem() } }
app.run()

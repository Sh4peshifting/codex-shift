import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // AppKit can consult this hook when the last window is merely ordered out.
  // Only a real close should terminate the app. Tray Quit calls terminate().
  var closingMainWindow = false

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return closingMainWindow
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

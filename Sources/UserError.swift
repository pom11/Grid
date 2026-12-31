import AppKit

/// One user-facing surface for "a change you just made was NOT persisted".
/// Menu-bar actions and panels have no window of their own to show an
/// inline error in, so a modal alert is the only honest surface. Always
/// presented on the main thread, async so it is safe from any caller.
enum UserError {
    static func couldNotSave(_ url: URL, _ error: Error) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Grid could not save your settings"
            alert.informativeText = """
            \(url.path) could not be written:
            \(error.localizedDescription)

            Your change is active right now but is NOT saved to disk, \
            and will be lost when Grid quits. The existing file was \
            left untouched.
            """
            alert.alertStyle = .critical
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
}

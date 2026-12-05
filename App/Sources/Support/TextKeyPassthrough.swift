#if os(macOS)
import AppKit

/// The Playback menu binds Space, ← and → with no modifier. Menu key equivalents are matched before
/// the focused text field sees the key, so without this the arrows skip audio instead of moving the
/// cursor. When a text view (including a text field's field editor) is first responder, hand those
/// keys straight to it; everywhere else the menu shortcuts work as before.
enum TextKeyPassthrough {
    private static var monitor: Any?
    private static let keyCodes: Set<UInt16> = [49, 123, 124] // Space, ←, →

    @MainActor static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            guard mods.isEmpty, keyCodes.contains(event.keyCode),
                  let textView = event.window?.firstResponder as? NSTextView, textView.isEditable
            else { return event }
            textView.keyDown(with: event)
            return nil
        }
    }
}
#endif

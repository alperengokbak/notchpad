// Types into the real QuickNoteView (off screen) and checks that the cursor stays where the typing is.
// Run with scripts/check-note-editor.sh. WidgetInputs here is a small stand-in with only what the view uses.
import AppKit
import SwiftUI

struct WidgetActions {
    var setQuickNote: (String) -> Void = { _ in }
    var beginNote: () -> Void = {}
    var endNote: () -> Void = {}
}
struct WidgetInputs { var quickNote = ""; var editingNote = false; var actions = WidgetActions() }

final class Model: ObservableObject {
    @Published var note: String
    @Published var editing = true
    init(_ note: String) { self.note = note }
    /// A fresh copy for every redraw, like AppModel.
    var inputs: WidgetInputs {
        WidgetInputs(quickNote: note, editingNote: editing, actions: WidgetActions(
            setQuickNote: { [weak self] in self?.note = $0 },
            beginNote: { [weak self] in self?.editing = true }, endNote: { [weak self] in self?.editing = false }))
    }
}
struct Root: View { @ObservedObject var model: Model; var body: some View { QuickNoteView(inputs: model.inputs) } }

func spin(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
func textView(in view: NSView) -> NSTextView? {
    (view as? NSTextView) ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
}
var failures = 0
func check<T: Equatable>(_ what: String, _ got: T, _ want: T) {
    if got != want { failures += 1 }
    print(got == want ? "ok  " : "FAIL", what, got == want ? "" : "got \(got), want \(want)")
}

NSApplication.shared.setActivationPolicy(.accessory)
let five = "one\ntwo\nthree\nfour\nfive"
func open(_ note: String) -> (Model, NSWindow) {
    let model = Model(note)
    let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 260, height: 120), styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: Root(model: model)); window.orderBack(nil); spin(0.4)
    return (model, window)
}
func type(_ text: String, into view: NSTextView, pause: Double) -> [Int] {
    text.map { view.insertText(String($0), replacementRange: NSRange(location: NSNotFound, length: 0)); if pause > 0 { spin(pause) }; return view.selectedRange().location }
}

let (model, window) = open(five)
let view = textView(in: window.contentView!)!
window.makeFirstResponder(view)
view.setSelectedRange(NSRange(location: 1, length: 0)); spin(0.1)
check("cursor after each letter on line 1", type("XYZ", into: view, pause: 0.1), [2, 3, 4])
check("note is saved", model.note, "oXYZne\ntwo\nthree\nfour\nfive")
view.setSelectedRange(NSRange(location: 10, length: 0)); spin(0.1)
_ = type("fast", into: view, pause: 0); spin(0.3)
check("fast typing on line 2 keeps every letter", model.note, "oXYZne\ntwofast\nthree\nfour\nfive")
check("cursor after fast typing", view.selectedRange().location, 14)
view.deleteBackward(nil); spin(0.1)
check("cursor after a delete", view.selectedRange().location, 13)
view.setSelectedRange(NSRange(location: 0, length: 6)); view.insertText("first", replacementRange: view.selectedRange()); spin(0.1)
check("replacing a word", model.note, "first\ntwofas\nthree\nfour\nfive")
view.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0)); model.editing = false; spin(0.3)
check("the last letter before Done is saved", model.note, "first!\ntwofas\nthree\nfour\nfive")
model.note = ""; model.editing = true; spin(0.4)
check("opens empty after Clear", textView(in: window.contentView!)?.string, "")
exit(failures == 0 ? 0 : 1)

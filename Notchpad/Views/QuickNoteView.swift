import SwiftUI

/// Quick note widget: click to write, Done / Esc / clicking elsewhere to finish. Saved as he types.
struct QuickNoteView: View {
    let inputs: WidgetInputs
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("QUICK NOTE").font(.system(size: 10, weight: .medium)).tracking(0.6)
                    .foregroundStyle(Color(white: 0.55))
                Spacer()
                if inputs.editingNote {
                    Button("Done") { inputs.actions.endNote() }.buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                } else if !inputs.quickNote.isEmpty {
                    Button("Clear") { inputs.actions.setQuickNote("") }.buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(white: 0.6))
                        .help("Delete the note")
                }
            }
            if inputs.editingNote {
                NoteEditor(note: inputs.quickNote, save: inputs.actions.setQuickNote)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.12)))
                    .focused($focused)
                    .onExitCommand { inputs.actions.endNote() }
                    .onAppear { DispatchQueue.main.async { focused = true } }
                    .environment(\.colorScheme, .dark)
            } else {
                Text(inputs.quickNote.isEmpty ? "Click to write a note" : inputs.quickNote)
                    .font(.system(size: 12))
                    .foregroundStyle(inputs.quickNote.isEmpty ? Color(white: 0.5) : .white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { inputs.actions.beginNote() }
                    .help("Click to edit")
            }
        }
    }
}

/// The text box. It keeps the text itself while he types and saves every change. Reading the text back from
/// `inputs` doesn't work: that is a copy from the last redraw, one letter behind, so the box would put the
/// old text back and move the cursor to the end.
private struct NoteEditor: View {
    let save: (String) -> Void
    @State private var text: String

    init(note: String, save: @escaping (String) -> Void) {
        self.save = save
        _text = State(initialValue: note)
    }

    var body: some View {
        TextEditor(text: Binding(get: { text }, set: { new in
            guard new != text else { return }
            text = new
            save(new)
        }))
    }
}

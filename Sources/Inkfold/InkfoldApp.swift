import SwiftUI
import UniformTypeIdentifiers

@main
struct InkfoldApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: InkfoldDocument()) { configuration in
            WorkspaceView(
                document: configuration.$document,
                fileURL: configuration.fileURL
            )
            .modifier(ReadingToolbar())
        }
        .commands { InkfoldFormatCommands() }
    }
}

private struct InkfoldFormatCommands: Commands {
    @FocusedValue(\.inkfoldFormatAction) private var format

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("加粗") { format?(.bold) }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(format == nil)
            Button("斜体") { format?(.italic) }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(format == nil)
        }
    }
}
private struct ReadingToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.windowToolbarFullScreenVisibility(.visible)
        } else {
            content
        }
    }
}

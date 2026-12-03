#if TOOLSMITH_DEV
import AppKit

/// The shelf's development aids, run from the command line of a development build.
extension DropShelfModule {
    func runDevelopmentAid(_ arguments: [String]) {
        // `--shelf-drop-test <file> <file>`: after two seconds, hand the shelf what a drop would carry,
        // through the same reading as a real drop: the two files together, a text, a PNG image and a
        // link, each on a pasteboard of its own.
        if let index = arguments.firstIndex(of: "--shelf-drop-test"), index + 2 < arguments.count {
            let files = [arguments[index + 1], arguments[index + 2]].map { URL(fileURLWithPath: $0) as NSURL }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                @MainActor func drop(_ write: (NSPasteboard) -> Void) -> Bool {
                    let pasteboard = NSPasteboard(name: NSPasteboard.Name("toolsmith.shelf-drop-test"))
                    pasteboard.clearContents()
                    write(pasteboard)
                    return self.controller.add(from: pasteboard)
                }
                let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
                    NSColor.systemTeal.setFill()
                    rect.fill()
                    return true
                }
                let png = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) } ?? Data()
                let results = [
                    drop { $0.writeObjects(files) },
                    drop { $0.setString("shelf drop test text", forType: .string) },
                    drop { $0.setData(png, forType: .png) },
                    drop { $0.writeObjects([URL(string: "https://example.com/shelf")! as NSURL]) },
                ]
                NSLog("shelf drop test: %@", results.map { $0 ? "taken" : "refused" }.joined(separator: ", "))
            }
        }
    }
}
#endif

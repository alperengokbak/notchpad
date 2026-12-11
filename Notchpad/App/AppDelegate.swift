import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var windowController: NotchWindowController?

    private var sheetWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let path = DebugTools.argument(after: "--widget-sheet") {
            renderWidgetSheet(to: path)
            return
        }
        let forceOpen = DebugTools.flag("--force-open")
        let controller = NotchWindowController(model: model, forceOpen: forceOpen)
        controller.start()
        windowController = controller
        if DebugTools.flag("--edit") { model.beginEditing() }
        if let kind = DebugTools.argument(after: "--editor") { model.openEditorForDebug(kind) }
        if let path = DebugTools.argument(after: "--set-background") { model.useBackground(from: URL(fileURLWithPath: path)) }
        if DebugTools.argument(after: "--menu-dump") != nil || DebugTools.argument(after: "--menu-action") != nil {
            model.runMenuDebug()
        }
        if DebugTools.flag("--selftest-volume") {
            Task { await model.runVolumeSelfTest(); NSApp.terminate(nil) }
        }
        if DebugTools.flag("--selftest-write") {
            Task { await model.runWriteSelfTest(); NSApp.terminate(nil) }
        }
        if DebugTools.flag("--gallery") {
            model.beginEditing()
            model.showGallery = true
        }
        if let path = DebugTools.argument(after: "--snapshot-gallery") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let view = controller.galleryContentView { DebugTools.snapshot(view, to: path) }
                NSApp.terminate(nil)
            }
        }
        if let path = DebugTools.argument(after: "--drop-file") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [model] in model.dropFiles([URL(fileURLWithPath: path)]) }
        }
        if DebugTools.flag("--org-app-dialog") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [model] in model.useOrganisationApp() }
        }
        if DebugTools.flag("--dump-lock-menu") {  // prints the Lock Screen submenu to stdout and quits (Debug builds)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                func dump(_ menu: NSMenu, _ depth: Int) {
                    for item in menu.items where !item.isSeparatorItem {
                        print(String(repeating: "  ", count: depth) + (item.state == .on ? "✓ " : "") + item.title)
                        if let sub = item.submenu { dump(sub, depth + 1) }
                    }
                }
                dump(NSMenu(title: "").with(PanelMenu.lockScreenItem()), 0)
                fflush(stdout)
                NSApp.terminate(nil)
            }
        }
        if let path = DebugTools.argument(after: "--snapshot") {
            let delay = DebugTools.argument(after: "--snapshot-delay").flatMap(Double.init) ?? 1.5
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                if let view = controller.contentView { DebugTools.snapshot(view, to: path) }
                NSApp.terminate(nil)
            }
        }
    }

    /// Renders `WidgetSheet` off screen, saves it and quits.
    private func renderWidgetSheet(to path: String) {
        let host = NSHostingView(rootView: WidgetSheet(inputs: DemoData.inputs(now: Date())))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: host.frame.width, height: host.frame.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        sheetWindow = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            DebugTools.snapshot(host, to: path)
            NSApp.terminate(nil)
        }
    }
}

private extension NSMenu {
    func with(_ item: NSMenuItem) -> NSMenu { addItem(item); return self }
}

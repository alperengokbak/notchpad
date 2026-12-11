import AppKit
import NotchpadCore

/// The right-clicked widget's part of the menu, shown above the general items.
struct WidgetMenuSection {
    let kind: WidgetKind
    let title: String
    let items: [NSMenuItem]
}

/// Right-click menu on the open panel. On a widget, that widget's actions come first.
@MainActor
enum PanelMenu {
    static func make(widget: WidgetMenuSection? = nil, shelf: ShelfStore?, editing: Bool, onEditWidgets: @escaping () -> Void,
                     micShown: Bool, onToggleMic: @escaping () -> Void,
                     closedMusicShown: Bool, onToggleClosedMusic: @escaping () -> Void,
                     hasBackground: Bool = false, onChooseBackground: @escaping () -> Void = {},
                     onRemoveBackground: @escaping () -> Void = {},
                     toggles: [MenuToggle] = [], extraItems: [NSMenuItem] = []) -> NSMenu {
        let menu = NSMenu()
        if let widget {
            menu.addItem(.sectionHeader(title: widget.title))
            widget.items.forEach(menu.addItem)
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "Notchpad"))
        }
        let edit = NSMenuItem(title: editing ? "Done editing" : "Edit widgets…",
                              action: #selector(MenuTarget.editWidgets), keyEquivalent: "")
        edit.target = MenuTarget.shared
        MenuTarget.shared.onEditWidgets = onEditWidgets
        menu.addItem(edit)
        menu.addItem(.separator())
        // The Shelf widget's own section already has these.
        if let shelf, shelf.hasUnpinned, widget?.kind != .shelf {
            let clear = NSMenuItem(title: "Clear shelf", action: #selector(MenuTarget.clearShelf), keyEquivalent: "")
            clear.target = MenuTarget.shared
            MenuTarget.shared.shelf = shelf
            menu.addItem(clear)
            let airdrop = NSMenuItem(title: "AirDrop all files", action: #selector(MenuTarget.airdropAll), keyEquivalent: "")
            airdrop.target = MenuTarget.shared
            menu.addItem(airdrop)
            menu.addItem(.separator())
        }
        if AppModel.micIndicatorAvailable {
            let mic = NSMenuItem(title: "Show microphone indicator", action: #selector(MenuTarget.toggleMic), keyEquivalent: "")
            mic.target = MenuTarget.shared
            mic.state = micShown ? .on : .off
            MenuTarget.shared.onToggleMic = onToggleMic
            menu.addItem(mic)
        }
        let music = NSMenuItem(title: "Show music on closed notch", action: #selector(MenuTarget.toggleClosedMusic), keyEquivalent: "")
        music.target = MenuTarget.shared
        music.state = closedMusicShown ? .on : .off
        MenuTarget.shared.onToggleClosedMusic = onToggleClosedMusic
        menu.addItem(music)
        for t in toggles {
            let item = ClosureMenuItem(t.title, t.action)
            item.state = t.isOn == true ? .on : .off
            menu.addItem(item)
        }
        extraItems.forEach(menu.addItem)
        menu.addItem(.separator())
        let chooseBG = NSMenuItem(title: hasBackground ? "Change background image…" : "Choose background image…",
                                  action: #selector(MenuTarget.chooseBackground), keyEquivalent: "")
        chooseBG.target = MenuTarget.shared
        MenuTarget.shared.onChooseBackground = onChooseBackground
        menu.addItem(chooseBG)
        if hasBackground {
            let removeBG = NSMenuItem(title: "Remove background image", action: #selector(MenuTarget.removeBackground), keyEquivalent: "")
            removeBG.target = MenuTarget.shared
            MenuTarget.shared.onRemoveBackground = onRemoveBackground
            menu.addItem(removeBG)
        }
        menu.addItem(.separator())
        menu.addItem(lockScreenItem())
        let login = NSMenuItem(title: "Launch at login", action: #selector(MenuTarget.toggleLogin), keyEquivalent: "")
        login.target = MenuTarget.shared
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Notchpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }
}

extension PanelMenu {
    /// "Lock Screen ▸": the same three rows as System Settings. Read fresh each time the menu opens.
    static func lockScreenItem() -> NSMenuItem {
        let snapshot = LockScreenSettings.read()
        let item = NSMenuItem(title: "Lock Screen", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        if let battery = snapshot.displaySleep.battery {
            sub.addItem(displaySleepRow("Turn display off on battery when inactive", .battery, current: battery))
        }
        if let power = snapshot.displaySleep.power {
            sub.addItem(displaySleepRow("Turn display off on power adapter when inactive", .power, current: power))
        }
        sub.addItem(.separator())
        let password = NSMenuItem(title: "Require password after screen saver begins or display is turned off: "
                                  + (snapshot.passwordDelay.map(LockScreen.label(forPassword:)) ?? "unknown"),
                                  action: nil, keyEquivalent: "")
        password.isEnabled = false
        sub.addItem(password)
        let change = NSMenuItem(title: "Change in System Settings…", action: #selector(MenuTarget.openLockScreenSettings), keyEquivalent: "")
        change.target = MenuTarget.shared
        sub.addItem(change)
        item.submenu = sub
        return item
    }

    private static func displaySleepRow(_ title: String, _ source: LockScreen.Source, current: Int) -> NSMenuItem {
        let row = NSMenuItem(title: "\(title): \(LockScreen.label(minutes: current))", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for minutes in LockScreen.choices(current: current) {
            let choice = NSMenuItem(title: LockScreen.label(minutes: minutes), action: #selector(MenuTarget.setDisplaySleep(_:)), keyEquivalent: "")
            choice.target = MenuTarget.shared
            choice.representedObject = [source.rawValue, minutes] as [Any]
            choice.state = minutes == current ? .on : .off
            choices.addItem(choice)
        }
        row.submenu = choices
        return row
    }
}

@MainActor
final class MenuTarget: NSObject {
    @objc func setDisplaySleep(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Any], pair.count == 2,
              let name = pair[0] as? String, let source = LockScreen.Source(rawValue: name), let minutes = pair[1] as? Int else { return }
        LockScreenSettings.setDisplaySleep(source, minutes: minutes)
    }

    @objc func openLockScreenSettings() {
        LockScreenSettings.openSystemSettings()
    }

    static let shared = MenuTarget()
    weak var shelf: ShelfStore?
    var onEditWidgets: (() -> Void)?
    var onToggleMic: (() -> Void)?
    var onToggleClosedMusic: (() -> Void)?
    var onChooseBackground: (() -> Void)?
    var onRemoveBackground: (() -> Void)?

    @objc func chooseBackground() {
        onChooseBackground?()
    }

    @objc func removeBackground() {
        onRemoveBackground?()
    }

    @objc func toggleMic() {
        onToggleMic?()
    }

    @objc func toggleClosedMusic() {
        onToggleClosedMusic?()
    }

    @objc func editWidgets() {
        onEditWidgets?()
    }

    @objc func clearShelf() {
        shelf?.clear()
    }

    @objc func airdropAll() {
        if let urls = shelf?.availableURLs() { AirDrop.send(urls) }
    }

    @objc func toggleLogin() {
        LoginItem.toggleWithFeedback()
    }
}

/// An on/off item in the settings menu.
struct MenuToggle {
    let title: String
    /// nil = a plain item without a checkmark.
    let isOn: Bool?
    let action: () -> Void
}

import AppKit
import Foundation

/// Prevents macOS 26 (Tahoe) Edit menu flicker caused by SwiftUI's `AppKitMainMenuItem`
/// calling `-[NSMenu setItemArray:]` and racing with AppKit's asynchronous insertion of
/// Writing Tools / AutoFill / Dictation / Emoji items.
@MainActor
final class MainMenuStabilizer: NSObject {
    private var mainMenuObserver: NSKeyValueObservation?
    private var delegateObserver: NSKeyValueObservation?
    private weak var observedEditMenu: NSMenu?

    nonisolated override init() {
        super.init()
    }

    static func findEditMenu(in mainMenu: NSMenu) -> NSMenu? {
        let standardSelectors: Set<Selector> = [
            #selector(NSText.cut(_:)),
            #selector(NSText.copy(_:)),
            #selector(NSText.paste(_:)),
            #selector(NSText.selectAll(_:))
        ]
        for item in mainMenu.items {
            guard let submenu = item.submenu else { continue }
            if submenu.items.contains(where: { menuItem in
                guard let action = menuItem.action else { return false }
                return standardSelectors.contains(action)
            }) {
                return submenu
            }
        }
        return mainMenu.item(withTitle: "Edit")?.submenu
    }

    static func stabilize(editMenu: NSMenu) {
        if editMenu.items.isEmpty {
            editMenu.delegate?.menuNeedsUpdate?(editMenu)
        }
        if editMenu.delegate != nil {
            editMenu.delegate = nil
        }
        editMenu.autoenablesItems = true
    }

    func install() {
        stabilizeCurrentMainMenu()
        DispatchQueue.main.async { [weak self] in
            self?.stabilizeCurrentMainMenu()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.stabilizeCurrentMainMenu()
        }
        mainMenuObserver = NSApp.observe(\.mainMenu, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.stabilizeCurrentMainMenu()
                }
            }
        }
    }

    func stabilizeCurrentMainMenu() {
        guard let mainMenu = NSApp.mainMenu,
              let editMenu = Self.findEditMenu(in: mainMenu) else { return }
        Self.stabilize(editMenu: editMenu)
        if observedEditMenu !== editMenu {
            observedEditMenu = editMenu
            delegateObserver = editMenu.observe(\.delegate, options: [.new]) { [weak self] menu, _ in
                guard menu.delegate != nil else { return }
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        self?.stabilizeCurrentMainMenu()
                    }
                }
            }
        }
    }
}

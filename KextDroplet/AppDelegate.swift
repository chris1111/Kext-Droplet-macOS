//
//  AppDelegate.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Creates the main window (dark look of the original Kext-Droplet mockup),
//  builds the menu bar (About / Save Log… / Quit / Edit) and wires the
//  SwiftUI content view to the shared KextModel.
//

import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var window: NSWindow?
    private let model = KextModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the dark appearance of the Kext-Droplet mockup in any system theme.
        NSApp.appearance = NSAppearance(named: .darkAqua)

        setupMenu()

        let contentRect = NSRect(x: 0, y: 0, width: 560, height: 680)
        let window = NSWindow(contentRect: contentRect,
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered,
                              defer: false)
        window.title = "Kext-Droplet-macOS"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView().environmentObject(model))
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window

        model.sipBlockedHandler = { [weak self] in
            self?.showSipAlertAndQuit()
        }

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        model.log("Kext-Droplet-macOS v\(version)")
        model.log("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let appPath = Bundle.main.bundleURL.path
        model.log("App path: \(appPath)")
        if appPath.contains("AppTranslocation") {
            model.log("!! WARNING: the app runs from a translocated read-only copy.")
            model.log("   Move it to /Applications, then in Terminal run:")
            model.log("   xattr -dr com.apple.quarantine '/Applications/Kext-Droplet-macOS.app'")
            model.log("   and reopen it — otherwise the admin authorization may fail.")
            showTranslocationWarning()
        }
        model.log("Destination: \(KextInstaller.destination)")
        model.log("Drop third-party .kext bundles in the zone above.")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    // MARK: - Menu bar

    /// Menu bar: application menu (About / Quit), Log menu (Save Log…) and
    /// Edit menu (Copy / Select All act on the console). Plain AppKit —
    /// macOS 10.15 compatible. The About panel shows the version and the
    /// copyright from Info.plist (NSHumanReadableCopyright).
    private func setupMenu() {
        let mainMenu = NSMenu()

        // Application menu (the first item becomes the app menu).
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "Kext-Droplet-macOS")
        appItem.submenu = appMenu
        let aboutItem = appMenu.addItem(withTitle: L("MENU_ABOUT"),
                                        action: #selector(showAbout(_:)),
                                        keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(.separator())
        _ = appMenu.addItem(withTitle: L("MENU_QUIT"),
                            action: #selector(NSApplication.terminate(_:)),
                            keyEquivalent: "q")

        // Log menu.
        let logItem = NSMenuItem()
        mainMenu.addItem(logItem)
        let logMenu = NSMenu(title: L("MENU_LOG"))
        logItem.submenu = logMenu
        let saveItem = logMenu.addItem(withTitle: L("MENU_SAVE_LOG"),
                                       action: #selector(saveLog(_:)),
                                       keyEquivalent: "s")
        saveItem.target = self

        // Edit menu — the standard actions reach the log console through
        // the responder chain (nil target).
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: L("MENU_EDIT"))
        editItem.submenu = editMenu
        _ = editMenu.addItem(withTitle: L("MENU_CUT"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        _ = editMenu.addItem(withTitle: L("MENU_COPY"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        _ = editMenu.addItem(withTitle: L("MENU_PASTE"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        _ = editMenu.addItem(withTitle: L("MENU_SELECT_ALL"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        NSApp.mainMenu = mainMenu
    }

    /// Standard About panel, but with the original icon artwork passed
    /// explicitly. On macOS 26 Tahoe the system-provided app icon is drawn
    /// shrunk inside a white squircle; an image from the asset catalog is
    /// shown as-is, full size.
    @objc private func showAbout(_ sender: Any?) {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        if let icon = NSImage(named: "AboutIcon")?.copy() as? NSImage {
            icon.size = NSSize(width: 128, height: 128)
            options[.applicationIcon] = icon
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    /// Writes the console text to a .txt file chosen by the user.
    @objc private func saveLog(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.title = L("SAVE_PANEL_TITLE")
        panel.nameFieldStringValue = "Kext-Droplet-macOS-Log.txt"
        let text = model.logText
        let handler: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                self.model.log("-- log saved: \(url.path)")
            } catch {
                self.model.log("!! could not save the log: \(error.localizedDescription)")
            }
        }
        if let window = window {
            panel.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(panel.runModal())
        }
    }

    /// Greys out "Save Log…" while the console is empty.
    @objc private func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(saveLog(_:)) {
            return !model.logText.isEmpty
        }
        return true
    }

    // MARK: - Translocation warning

    /// Warn (without quitting) when Gatekeeper runs the app from a randomized
    /// read-only copy — admin authorization can silently fail from there.
    private func showTranslocationWarning() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("TRANSLOC_TITLE")
        alert.informativeText = L("TRANSLOC_BODY")
        alert.addButton(withTitle: L("TRANSLOC_CONTINUE"))
        alert.addButton(withTitle: L("BUTTON_QUIT"))

        if let window = window {
            alert.beginSheetModal(for: window) { response in
                if response == .alertSecondButtonReturn {
                    NSApp.terminate(nil)
                }
            }
        } else if alert.runModal() == .alertSecondButtonReturn {
            NSApp.terminate(nil)
        }
    }

    // MARK: - SIP guard

    /// Called by the model whenever SIP is detected as enabled:
    /// inform the user and quit, as requested.
    private func showSipAlertAndQuit() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L("SIP_ALERT_TITLE")
        alert.informativeText = L("SIP_ALERT_BODY")
        alert.addButton(withTitle: L("BUTTON_QUIT"))

        if let window = window {
            alert.beginSheetModal(for: window) { _ in
                NSApp.terminate(nil)
            }
        } else {
            _ = alert.runModal()
            NSApp.terminate(nil)
        }
    }
}

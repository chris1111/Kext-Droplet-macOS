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
        _ = appMenu.addItem(withTitle: "About Kext-Droplet-macOS",
                            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                            keyEquivalent: "")
        appMenu.addItem(.separator())
        _ = appMenu.addItem(withTitle: "Quit Kext-Droplet-macOS",
                            action: #selector(NSApplication.terminate(_:)),
                            keyEquivalent: "q")

        // Log menu.
        let logItem = NSMenuItem()
        mainMenu.addItem(logItem)
        let logMenu = NSMenu(title: "Log")
        logItem.submenu = logMenu
        let saveItem = logMenu.addItem(withTitle: "Save Log…",
                                       action: #selector(saveLog(_:)),
                                       keyEquivalent: "s")
        saveItem.target = self

        // Edit menu — the standard actions reach the log console through
        // the responder chain (nil target).
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        _ = editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        _ = editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        _ = editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        _ = editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        NSApp.mainMenu = mainMenu
    }

    /// Writes the console text to a .txt file chosen by the user.
    @objc private func saveLog(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.title = "Save the installation log"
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
        alert.messageText = "The app runs from a translocated copy"
        alert.informativeText = """
            Gatekeeper moved this app to a temporary read-only location.\n\n            1. Quit the app.\n            2. Move Kext-Droplet-macOS.app to /Applications.\n            3. In Terminal run:\n                xattr -dr com.apple.quarantine '/Applications/Kext-Droplet-macOS.app'\n\n            4. Reopen the app from /Applications.\n\n            Continuing from the translocated copy may fail silently\n            when the administrator password dialog appears.
            """
        alert.addButton(withTitle: "Continue anyway")
        alert.addButton(withTitle: "Quit")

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
        alert.messageText = "System Integrity Protection is enabled"
        alert.informativeText = """
            Third-party kexts cannot be installed while SIP is enabled.

            Boot into macOS Recovery, open Terminal and run:
                csrutil disable

            then reboot, and relaunch Kext-Droplet-macOS.

            The application will now quit.
            """
        alert.addButton(withTitle: "Quit")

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

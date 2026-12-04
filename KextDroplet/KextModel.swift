//
//  KextModel.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Shared state: dropped kext queue, console log, install orchestration.
//

import Foundation
import Combine

final class KextModel: ObservableObject {

    @Published var items: [KextItem] = []
    @Published var logText: String = ""
    @Published var isInstalling = false
    @Published var dropActive = false
    @Published var statusMessage = "Waiting for kexts… drop third-party .kext bundles above."

    /// Set by AppDelegate — shows the SIP alert and quits the app.
    var sipBlockedHandler: (() -> Void)?

    private static let logFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    // MARK: - SIP

    func refreshSipStatus() {
        let status = SipChecker.check()
        log("SIP: \(SipChecker.description(of: status))")
        if status != .disabled {
            statusMessage = "System Integrity Protection is enabled."
            sipBlockedHandler?()
        }
    }

    // MARK: - Dropping

    func handleDrop(_ urls: [URL]) {
        var added = 0

        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                log("!! '\(url.lastPathComponent)' does not exist — skipped")
                continue
            }

            if isDirectory.boolValue && url.pathExtension.lowercased() == "kext" {
                added += appendKext(url: url)
            } else if isDirectory.boolValue {
                // A folder: pick up every .kext bundle it contains (1 level deep).
                let found = (try? FileManager.default.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: nil,
                    options: []))?
                    .filter { $0.pathExtension.lowercased() == "kext" } ?? []
                if found.isEmpty {
                    log("!! No .kext found in folder '\(url.lastPathComponent)'")
                } else {
                    for kext in found { added += appendKext(url: kext) }
                }
            } else {
                log("!! '\(url.lastPathComponent)' is not a kext bundle — skipped")
            }
        }

        if added > 0 {
            log("-- \(added) kext(s) added — \(items.count) in queue")
        }
        updateStatus()
    }

    @discardableResult
    private func appendKext(url: URL) -> Int {
        let item = KextItem.examine(url: url)
        if items.contains(where: { $0.id == item.id }) {
            log("-- '\(item.name)' is already in the queue — ignored")
            return 0
        }
        items.append(item)
        switch item.status {
        case .ready:
            log("OK \(item.name)  [\(item.bundleID)]")
        case .appleKext:
            log("!! \(item.name)  Apple kext (\(item.bundleID)) — Apple kexts do not work in /Library/Extensions")
        case .invalid(let reason):
            log("!! \(item.name)  \(reason)")
        }
        return 1
    }

    /// Clears the queue AND the console log (never touches the system —
    /// installed kexts stay in /Library/Extensions).
    func clear() {
        items.removeAll()
        logText = ""
        updateStatus()
    }

    private var readyItems: [KextItem] {
        items.filter { $0.status == .ready }
    }

    private func updateStatus() {
        guard !isInstalling else { return }
        let ready = readyItems.count
        if ready == 0 {
            statusMessage = items.isEmpty
                ? "Waiting for kexts… drop third-party .kext bundles above."
                : "No installable kext — Apple kexts and invalid bundles are refused."
        } else {
            statusMessage = "\(ready) kext(s) ready to install in /Library/Extensions."
        }
    }

    // MARK: - Install

    func install() {
        guard !isInstalling else { return }

        // Enforce the SIP rule right before running anything with sudo.
        let sip = SipChecker.check()
        guard sip == .disabled else {
            log("SIP: \(SipChecker.description(of: sip))")
            statusMessage = "SIP is enabled — installation refused."
            sipBlockedHandler?()
            return
        }

        let ready = readyItems
        guard !ready.isEmpty else {
            statusMessage = "No valid kext to install."
            return
        }

        isInstalling = true
        statusMessage = "Installing… enter your administrator password in the dialog."

        log("")
        log("-- Installing \(ready.count) kext(s) in \(KextInstaller.destination) --")
        log("-- staging the kexts in a user-readable temp folder first --")
        if KextInstaller.helperAvailable {
            log("$ privileged step: compiled kext-helper (copy/chown/chmod/touch in-process)")
        } else {
            log("$ privileged step: POSIX fallback script (kext-helper not found)")
        }
        log("$ mkdir -p '\(KextInstaller.destination)'")
        for item in ready {
            let destination = "\(KextInstaller.destination)/\(item.name)"
            log("$ ditto '\(item.url.path)' '\(destination)'")
            log("$ chown -R root:wheel '\(destination)'")
            log("$ chmod -R 755 '\(destination)'")
        }
        log("$ touch '\(KextInstaller.destination)/'")

        KextInstaller.install(urls: ready.map { $0.url }) { [weak self] result in
            DispatchQueue.main.async {
                self?.finishInstall(result)
            }
        }
    }

    private func finishInstall(_ result: InstallResult) {
        isInstalling = false

        if result.canceled && result.results.isEmpty {
            statusMessage = "Installation canceled."
            log("!! Canceled by user.")
            return
        }

        if !result.executed {
            statusMessage = "Installation failed — see the log below."
            log("!! Could not start the installer — nothing was installed.")
            let err = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !err.isEmpty { log("!! \(err)") }
            return
        }

        // No marker came back: the root script never executed (password
        // refused, dialog dismissed, osascript error). Nothing was touched.
        if !result.scriptRan {
            statusMessage = "Nothing was installed — the sudo script did not run."
            log("!! The install script did not run — nothing was installed.")
            log("   osascript exited with code \(result.exitCode) (\(result.reason))")
            if result.reason == "signal" {
                log("   osascript was killed by the system — usually a security")
                log("   denial (TCC/authorization) against the requesting app.")
            }
            let err = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !err.isEmpty {
                log("!! osascript: \(err)")
            }
            if !result.rawScriptOutput.isEmpty {
                log("   script output had no markers:")
                for line in result.rawScriptOutput.split(separator: "\n").prefix(6) {
                    log("   | \(line)")
                }
            }
            log("   Common causes: wrong password, dialog dismissed or refused.")
            log("   If the password dialog never appeared, or this repeats:")
            log("   1. move the app to /Applications")
            log("   2. in Terminal run:")
            log("      xattr -dr com.apple.quarantine '/Applications/Kext-Droplet-macOS.app'")
            log("   3. reopen the app and try again.")
            log("   Nothing was modified — drop the kexts and retry.")
            return
        }

        var ok = 0
        for entry in result.results {
            if entry.success {
                ok += 1
                log("OK \(entry.name) installed — owner root:wheel, mode 755")
            } else {
                var reasons: [String] = []
                if !entry.copyOK  { reasons.append("copy failed") }
                if !entry.chownOK { reasons.append("chown failed") }
                if !entry.chmodOK { reasons.append("chmod failed") }
                log("!! \(entry.name) — \(reasons.joined(separator: ", "))")
            }
        }

        if !result.scriptErrors.isEmpty {
            log("-- Script error details:")
            for line in result.scriptErrors {
                log("   \(line)")
            }
        }

        if result.touchOK {
            log("OK touch '\(KextInstaller.destination)/' — kext cache rebuild triggered")
        } else {
            log("!! touch '\(KextInstaller.destination)/' failed — refresh the kext cache manually in Terminal:")
            log("   sudo mkdir -p /Library/Extensions      # only if the folder is missing")
            log("   sudo touch /Library/Extensions")
            if let touchError = result.touchError, !touchError.isEmpty {
                log("   (touch reported: \(touchError))")
            }
        }

        if !result.results.isEmpty && ok == result.results.count && result.touchOK {
            statusMessage = "Done — \(ok) kext(s) installed. Restart your Mac to load them. If macOS shows a security prompt, approve the kexts in System Settings ▸ Privacy & Security."
            log("")
            log("Restart required. If macOS blocked a kext, allow it in")
            log("System Settings ▸ Privacy & Security — or it loads silently")
            log("when SIP is disabled.")
        } else if ok > 0 && ok == result.results.count {
            // Everything copied with correct permissions, only the cache
            // refresh (touch) failed — give the exact recovery command.
            statusMessage = "Installed \(ok) kext(s) — but the cache refresh failed. In Terminal run: sudo touch /Library/Extensions — then restart."
        } else if ok > 0 {
            statusMessage = "Installed \(ok)/\(result.results.count) kext(s) — see the log below."
        } else {
            statusMessage = "Installation failed — see the log below."
            if !result.stderr.isEmpty {
                log("!! osascript: \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
        }
    }

    // MARK: - Log

    func log(_ line: String) {
        let stamp = KextModel.logFormatter.string(from: Date())
        logText += stamp + "  " + line + "\n"
    }
}

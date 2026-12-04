//
//  SipChecker.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Verifies that System Integrity Protection is disabled before any
//  kext installation. `csrutil status` requires no root privileges.
//

import Foundation

enum SipStatus: Equatable {
    case disabled
    case enabled
    case unknown(String)
}

struct SipChecker {

    /// Runs `/usr/bin/csrutil status` and parses the result.
    static func check() -> SipStatus {
        guard let output = Shell.run("/usr/bin/csrutil", ["status"]) else {
            return .unknown("csrutil could not be executed")
        }

        let lowered = output.stdout.lowercased()
        guard !lowered.isEmpty else {
            return .unknown("csrutil returned no output (stderr: \(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))")
        }

        // NB: "disabled" is tested first — custom configurations may
        // print extra flags after the status word.
        if lowered.contains("disabled") {
            return .disabled
        }
        if lowered.contains("enabled") {
            return .enabled
        }
        return .unknown("unexpected csrutil output: \(output.stdout.trimmingCharacters(in: .whitespacesAndNewlines))")
    }

    static func description(of status: SipStatus) -> String {
        switch status {
        case .disabled:
            return "disabled — third-party kexts can be installed"
        case .enabled:
            return "ENABLED — installation is blocked, the app will quit"
        case .unknown(let reason):
            return "unknown (\(reason))"
        }
    }
}

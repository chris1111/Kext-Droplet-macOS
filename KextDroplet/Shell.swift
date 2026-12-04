//
//  Shell.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Small helpers to run processes and escape strings for /bin/sh and AppleScript.
//

import Foundation

enum Shell {

    struct Result {
        let exitCode: Int32
        /// "exit" (normal termination) or "signal" (killed — e.g. TCC denial).
        let terminationReason: String
        let stdout: String
        let stderr: String
    }

    /// Runs a binary and captures stdout/stderr.
    /// Output sizes here are small (csrutil status / osascript markers).
    static func run(_ launchPath: String, _ arguments: [String]) -> Result? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return nil
        }

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return Result(
            exitCode: process.terminationStatus,
            terminationReason: process.terminationReason == .exit ? "exit" : "signal",
            stdout: String(data: stdoutData, encoding: .utf8) ?? "",
            stderr: String(data: stderrData, encoding: .utf8) ?? ""
        )
    }

    /// POSIX single-quote escaping: it's → 'it'\''s'
    static func shellEscape(_ string: String) -> String {
        "'" + string.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Escapes a string for an AppleScript double-quoted literal.
    static func appleScriptEscape(_ string: String) -> String {
        var result = string
        result = result.replacingOccurrences(of: "\\", with: "\\\\")
        result = result.replacingOccurrences(of: "\"", with: "\\\"")
        return result
    }
}

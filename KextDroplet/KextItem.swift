//
//  KextItem.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Model of a dropped kext bundle. Third-party only: any bundle whose
//  CFBundleIdentifier starts with "com.apple." is refused (Apple kexts
//  do not work in /Library/Extensions).
//

import Foundation

struct KextItem: Identifiable, Equatable {

    enum Status: Equatable {
        case ready
        case appleKext
        case invalid(String)
    }

    let id: String            // standardized file path
    let url: URL
    let name: String
    let bundleID: String
    let status: Status

    var statusText: String {
        switch status {
        case .ready:
            return L("ROW_STATUS_READY")
        case .appleKext:
            return L("ROW_STATUS_APPLE")
        case .invalid(let reason):
            return LF("ROW_STATUS_INVALID", reason)
        }
    }

    static func examine(url: URL) -> KextItem {
        let name = url.lastPathComponent
        let id = url.standardizedFileURL.path

        guard name.lowercased().hasSuffix(".kext") else {
            return KextItem(id: id, url: url, name: name, bundleID: "",
                            status: .invalid(L("REASON_NOT_KEXT")))
        }
        guard let bundle = Bundle(url: url) else {
            return KextItem(id: id, url: url, name: name, bundleID: "",
                            status: .invalid(L("REASON_MISSING_PLIST")))
        }
        let bundleID = bundle.bundleIdentifier ?? ""
        if bundleID.isEmpty {
            return KextItem(id: id, url: url, name: name, bundleID: "",
                            status: .invalid(L("REASON_NO_BUNDLE_ID")))
        }
        if bundleID.hasPrefix("com.apple.") {
            return KextItem(id: id, url: url, name: name, bundleID: bundleID,
                            status: .appleKext)
        }
        return KextItem(id: id, url: url, name: name, bundleID: bundleID,
                        status: .ready)
    }
}

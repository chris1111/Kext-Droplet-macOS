//
//  L10n.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Tiny localization helpers. Every user-visible string goes through
//  NSLocalizedString so the <lang>.lproj folders inside the bundle supply
//  the translation for the current system language (16 languages:
//  da, de, en, es, fr-CA, fr, it, ja, ko, nl, pl, pt-PT, ru, sv, tr, zh-Hans).
//  Unknown languages fall back to the development region (English).
//

import Foundation

/// Localized string for a key in Localizable.strings.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Localized printf-style formatted string, e.g. "Install %d kext(s)".
func LF(_ key: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), arguments: args)
}

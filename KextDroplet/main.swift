//
//  main.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Classic AppKit entry point — guaranteed compatible macOS 10.15 (Catalina) → 26 (Tahoe).
//  All the visible UI is SwiftUI, hosted in an NSHostingView.
//

import AppKit

let appDelegate = AppDelegate()
let application = NSApplication.shared
application.delegate = appDelegate
application.setActivationPolicy(.regular)
application.run()

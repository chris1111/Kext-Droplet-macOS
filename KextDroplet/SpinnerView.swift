//
//  SpinnerView.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Indeterminate spinning progress indicator backed by NSProgressIndicator.
//  SwiftUI's own spinner view requires macOS 11+; NSProgressIndicator
//  works from macOS 10.15 through 26.
//

import SwiftUI
import AppKit

struct SpinnerView: NSViewRepresentable {

    func makeNSView(context: Context) -> NSProgressIndicator {
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.isIndeterminate = true
        indicator.controlSize = .regular
        indicator.startAnimation(nil)
        return indicator
    }

    func updateNSView(_ nsView: NSProgressIndicator, context: Context) {
        if nsView.isIndeterminate {
            nsView.startAnimation(nil)
        }
    }
}

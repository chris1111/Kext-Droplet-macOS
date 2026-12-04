//
//  ContentView.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Main UI — reproduces the Kext-Droplet-macOS mockup:
//  dark gray window, bordered drop zone with "Drop your Kexts here"
//  and the KEXT brick image in the middle, plus the queue, the install
//  button and the command log.
//

import SwiftUI

/// Dark palette of the mockup.
enum Palette {
    static let windowBackground = Color(red: 0.227, green: 0.227, blue: 0.235)
    static let zoneBackground   = Color(red: 0.161, green: 0.161, blue: 0.169)
    static let zoneBorder       = Color(red: 0.545, green: 0.545, blue: 0.575)
    static let logBackground    = Color(red: 0.13,  green: 0.13,  blue: 0.14)
    static let buttonGray       = Color(red: 0.32,  green: 0.32,  blue: 0.34)
    static let accentBlue       = Color(red: 0.04,  green: 0.52,  blue: 1.0)
    static let primaryText      = Color.white
    static let secondaryText    = Color(red: 0.72,  green: 0.72,  blue: 0.75)
    static let okGreen          = Color(red: 0.19,  green: 0.82,  blue: 0.35)
    static let warnOrange       = Color(red: 1.0,   green: 0.62,  blue: 0.04)
    static let badRed           = Color(red: 1.0,   green: 0.27,  blue: 0.23)
}

struct ContentView: View {

    @EnvironmentObject private var model: KextModel

    var body: some View {
        VStack(spacing: 12) {
            dropZone
                .padding(.horizontal, 16)
                .padding(.top, 16)

            sipRow
                .padding(.horizontal, 16)

            queueSection
                .padding(.horizontal, 16)

            actionRow
                .padding(.horizontal, 16)

            Text(verbatim: model.statusMessage)
                .font(.system(size: 12))
                .foregroundColor(Palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            LogView(text: model.logText)
                .frame(height: 128)
                .background(Palette.logBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Palette.zoneBorder.opacity(0.5), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
        .background(Palette.windowBackground)
        .onAppear {
            model.refreshSipStatus()
        }
    }

    // MARK: - Drop zone (mockup)

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(Palette.zoneBackground)
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(model.dropActive ? Palette.accentBlue : Palette.zoneBorder,
                              lineWidth: model.dropActive ? 3 : 2)
            VStack(spacing: 14) {
                Text("Drop your Kexts here")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(Palette.primaryText)
                Image("KextIcon")
                    .resizable()
                    .frame(width: 128, height: 128)
                    .opacity(model.dropActive ? 1.0 : 0.92)
                Text("Third-party .kext bundles — multiple files and folders supported")
                    .font(.system(size: 12))
                    .foregroundColor(Palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(height: 280)
        .overlay(
            // Transparent AppKit view layered on top — catches the drags.
            DropZoneView()
        )
    }

    // MARK: - SIP status

    private var sipRow: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Palette.okGreen)
                .frame(width: 9, height: 9)
            Text("SIP: disabled — ready for third-party kexts")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Palette.primaryText)
            Spacer()
            Text(verbatim: "/Library/Extensions")
                .font(.system(size: 11))
                .foregroundColor(Palette.secondaryText)
        }
    }

    // MARK: - Queue

    private var queueSection: some View {
        Group {
            if model.items.isEmpty {
                HStack {
                    Text("No kexts added yet.")
                        .font(.system(size: 12))
                        .foregroundColor(Palette.secondaryText)
                    Spacer()
                }
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(model.items) { item in
                            KextRow(item: item)
                        }
                    }
                    .padding(6)
                }
                .frame(height: 118)
                .background(Palette.zoneBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Palette.zoneBorder.opacity(0.5), lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Actions

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button(action: { model.clear() }) {
                Text(verbatim: "Clear")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(hasContent ? Palette.primaryText : Palette.secondaryText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Palette.buttonGray)
                    )
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!hasContent)

            if model.isInstalling {
                SpinnerView()
                    .frame(width: 24, height: 24)
            }

            Spacer()

            Button(action: { model.install() }) {
                Text(verbatim: installButtonTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(installEnabled ? Palette.primaryText : Palette.secondaryText)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(installEnabled ? Palette.accentBlue : Palette.buttonGray)
                    )
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!installEnabled)
        }
    }

    private var readyCount: Int {
        model.items.filter { $0.status == .ready }.count
    }

    /// Something to clear: kexts in the queue or lines in the console.
    private var hasContent: Bool {
        !model.items.isEmpty || !model.logText.isEmpty
    }

    private var installEnabled: Bool {
        readyCount > 0 && !model.isInstalling
    }

    private var installButtonTitle: String {
        if model.isInstalling {
            return "Installing…"
        }
        let suffix = readyCount == 1 ? "" : "s"
        return "Install \(readyCount) Kext\(suffix)"
    }
}

// MARK: - One kext row

struct KextRow: View {

    let item: KextItem

    var body: some View {
        HStack(spacing: 8) {
            Image("KextIcon")
                .resizable()
                .frame(width: 22, height: 22)
            Text(verbatim: item.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Palette.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(verbatim: item.statusText)
                .font(.system(size: 11))
                .foregroundColor(statusColor)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
    }

    private var statusColor: Color {
        switch item.status {
        case .ready:     return Palette.okGreen
        case .appleKext: return Palette.badRed
        case .invalid:   return Palette.warnOrange
        }
    }
}

//
//  DropZoneView.swift
//  Kext-Droplet-macOS
//
//  Created by chris1111 on 03/12/26.
//
//  Transparent AppKit view layered on top of the SwiftUI drop zone.
//  NSView drag & drop is used (instead of SwiftUI onDrop) because it is
//  rock solid from macOS 10.15 through 26 for file URLs.
//

import SwiftUI
import AppKit

struct DropZoneView: NSViewRepresentable {

    @EnvironmentObject private var model: KextModel

    func makeNSView(context: Context) -> DragDropView {
        let view = DragDropView()
        view.onFiles = { urls in
            model.handleDrop(urls)
        }
        view.hoverChanged = { active in
            model.dropActive = active
        }
        return view
    }

    func updateNSView(_ nsView: DragDropView, context: Context) {
        // Nothing to update — the view is transparent and stateless.
    }
}

final class DragDropView: NSView {

    var onFiles: (([URL]) -> Void)?
    var hoverChanged: ((Bool) -> Void)?

    private var isHovering = false {
        didSet {
            if isHovering != oldValue {
                hoverChanged?(isHovering)
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isHovering = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isHovering = false
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        isHovering = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isHovering = false
        let pasteboard = sender.draggingPasteboard
        guard
            let objects = pasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [NSURL],
            !objects.isEmpty
        else {
            return false
        }
        let urls = objects.filter { $0.isFileURL }.compactMap { $0.filePathURL }
        guard !urls.isEmpty else {
            return false
        }
        onFiles?(urls)
        return true
    }
}

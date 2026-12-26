import SwiftUI
import UniformTypeIdentifiers

enum RowDropEdge: Equatable {
    case top
    case bottom
}

struct RowReorderDropDelegate: DropDelegate {
    let section: String
    let targetID: String
    let orderedIDs: [String]
    @Binding var draggingID: String?
    @Binding var draggingSection: String?
    @Binding var dropTargetID: String?
    let onReorder: ([String]) -> Void

    private var isValidSource: Bool {
        draggingSection == section && draggingID != nil
    }

    func validateDrop(info: DropInfo) -> Bool {
        isValidSource
    }

    func dropEntered(info: DropInfo) {
        guard isValidSource, let source = draggingID, source != targetID else {
            if dropTargetID == targetID { dropTargetID = nil }
            return
        }
        dropTargetID = targetID
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isValidSource else { return DropProposal(operation: .forbidden) }
        if let source = draggingID, source != targetID {
            dropTargetID = targetID
        } else if dropTargetID == targetID {
            dropTargetID = nil
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetID == targetID {
            dropTargetID = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggingID = nil
            draggingSection = nil
            dropTargetID = nil
        }
        guard isValidSource,
              let source = draggingID,
              source != targetID,
              let from = orderedIDs.firstIndex(of: source),
              let to = orderedIDs.firstIndex(of: targetID) else {
            return false
        }
        var next = orderedIDs
        let moved = next.remove(at: from)
        next.insert(moved, at: to)
        guard next != orderedIDs else { return false }
        onReorder(next)
        return true
    }

    nonisolated static func dropEdge(
        for targetID: String,
        section: String,
        orderedIDs: [String],
        draggingID: String?,
        draggingSection: String?,
        dropTargetID: String?
    ) -> RowDropEdge? {
        guard draggingSection == section,
              dropTargetID == targetID,
              let source = draggingID,
              source != targetID,
              let from = orderedIDs.firstIndex(of: source),
              let to = orderedIDs.firstIndex(of: targetID) else {
            return nil
        }
        return from > to ? .top : .bottom
    }
}

struct RowDropIndicatorOverlay: View {
    let edge: RowDropEdge?

    var body: some View {
        if let edge {
            VStack {
                if edge == .bottom { Spacer(minLength: 0) }
                HStack(spacing: 0) {
                    Circle()
                        .fill(DQStyle.accent)
                        .frame(width: 5, height: 5)
                    Rectangle()
                        .fill(DQStyle.accent)
                        .frame(height: 2)
                }
                .padding(.horizontal, 4)
                if edge == .top { Spacer(minLength: 0) }
            }
            .allowsHitTesting(false)
        }
    }
}

extension View {
    @ViewBuilder
    func dragReorderable(
        enabled: Bool,
        id: String,
        section: String,
        orderedIDs: [String],
        draggingID: Binding<String?>,
        draggingSection: Binding<String?>,
        dropTargetID: Binding<String?>,
        onReorder: @escaping ([String]) -> Void
    ) -> some View {
        if enabled {
            let dropEdge = RowReorderDropDelegate.dropEdge(
                for: id,
                section: section,
                orderedIDs: orderedIDs,
                draggingID: draggingID.wrappedValue,
                draggingSection: draggingSection.wrappedValue,
                dropTargetID: dropTargetID.wrappedValue
            )
            self
                .opacity(draggingSection.wrappedValue == section && draggingID.wrappedValue == id && dropTargetID.wrappedValue != nil ? 0.45 : 1)
                .overlay(RowDropIndicatorOverlay(edge: dropEdge))
                .onHover { _ in
                    if draggingID.wrappedValue != nil && NSEvent.pressedMouseButtons == 0 {
                        draggingID.wrappedValue = nil
                        draggingSection.wrappedValue = nil
                        dropTargetID.wrappedValue = nil
                    }
                }
                .onDrag {
                    draggingID.wrappedValue = id
                    draggingSection.wrappedValue = section
                    return NSItemProvider(object: "\(section):\(id)" as NSString)
                }
                .onDrop(
                    of: [.text],
                    delegate: RowReorderDropDelegate(
                        section: section,
                        targetID: id,
                        orderedIDs: orderedIDs,
                        draggingID: draggingID,
                        draggingSection: draggingSection,
                        dropTargetID: dropTargetID,
                        onReorder: onReorder
                    )
                )
        } else {
            self
        }
    }
}

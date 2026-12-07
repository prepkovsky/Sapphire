import AppKit
import SapphireCore
import SwiftUI

/// A note pinned to the top of the screen, on an island like Now Playing's and in its theme: a yellow tile with a pin,
/// the note on up to three lines, and buttons to edit it right there, unpin it and delete it. While it's written, the
/// note is a text field, with buttons to save and cancel. Dragging anywhere else moves the island.
public struct NoteIsland: View {
    let theme: Theme
    let text: String
    /// Written in a text field on the island rather than shown.
    let isEditing: Bool
    /// What's typed so far, while `isEditing`.
    let draft: Binding<String>
    let isMoved: Bool
    let onEdit: () -> Void
    /// Takes the note off the screen, keeping it to pin again.
    let onUnpin: () -> Void
    let onDelete: () -> Void
    let onSave: () -> Void
    let onCancel: () -> Void
    let onDrag: (IslandDrag) -> Void
    let onPutBack: () -> Void
    /// Shows what's playing instead, from the blue button in the corner; `nil` while nothing is.
    let onSwitch: (() -> Void)?

    /// As big as Now Playing's without lyrics, so switching between them doesn't move anything.
    public static let size = NowPlayingIsland.size(showsLyrics: false)
    /// What the blue button in the corner says it does.
    public static let switchLabel = "Show Now Playing"
    /// How long the delete button waits for its second click.
    static let deleteConfirmation: Duration = .seconds(3)

    public init(theme: Theme = NowPlayingIsland.standardTheme, text: String, isEditing: Bool = false,
                draft: Binding<String> = .constant(""), isMoved: Bool = false, onEdit: @escaping () -> Void = {},
                onUnpin: @escaping () -> Void = {}, onDelete: @escaping () -> Void = {}, onSave: @escaping () -> Void = {},
                onCancel: @escaping () -> Void = {}, onDrag: @escaping (IslandDrag) -> Void = { _ in },
                onPutBack: @escaping () -> Void = {}, onSwitch: (() -> Void)? = nil) {
        self.theme = theme
        self.text = text
        self.isEditing = isEditing
        self.draft = draft
        self.isMoved = isMoved
        self.onEdit = onEdit
        self.onUnpin = onUnpin
        self.onDelete = onDelete
        self.onSave = onSave
        self.onCancel = onCancel
        self.onDrag = onDrag
        self.onPutBack = onPutBack
        self.onSwitch = onSwitch
    }

    public var body: some View {
        IslandCard(theme: theme, isMoved: isMoved, isDraggable: !isEditing, onDrag: onDrag, onPutBack: onPutBack,
                   switchLabel: Self.switchLabel, onSwitch: onSwitch) { _ in
            content
        }
    }

    /// What the island shows inside its card, for a card shared with the other island (`IslandCard`).
    public var content: some View {
        NoteIslandContent(island: self)
    }
}

/// The tile, the note or the field it's written in, and the buttons, on the island's card.
struct NoteIslandContent: View {
    let island: NoteIsland

    @FocusState private var isFocused: Bool
    /// The delete button was clicked once, and the next click deletes.
    @State private var confirmsDelete = false

    var body: some View {
        HStack(spacing: 12) {
            tile
            if island.isEditing {
                field
            } else {
                Text(island.text)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(island.text)
            }
            buttons
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pinned Note")
    }

    /// A small sticky note with a pin in it, in the Note widget's yellow, where Now Playing has its artwork.
    private var tile: some View {
        ZStack {
            WidgetColor.yellow.paper
            LinearGradient(colors: [.white.opacity(0.25), .clear], startPoint: .top, endPoint: .center)
            Image(systemName: "pin.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.55))
                .rotationEffect(.degrees(35))
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Return saves and Esc cancels; so does clicking anywhere off the island, which saves (`IslandHost`).
    private var field: some View {
        TextField("Write a note", text: island.draft, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1...3)
            .focused($isFocused)
            .onSubmit(island.onSave)
            .onExitCommand(perform: island.onCancel)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Its window takes the keyboard just after it shows the field, and focus doesn't hold until then.
            .task {
                for _ in 0..<20 where !isFocused {
                    isFocused = true
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            if island.isEditing {
                button("checkmark", "Save", action: island.onSave)
                button("xmark", "Cancel", action: island.onCancel)
            } else {
                button("pencil", "Edit", action: island.onEdit)
                button("pin.slash", "Unpin", action: island.onUnpin)
                deleteButton
            }
        }
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandControlStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    /// Asks for a second click, in red, rather than a dialog, which the island can't show. Back to normal after a
    /// few seconds without one.
    private var deleteButton: some View {
        Button {
            if confirmsDelete { island.onDelete() } else { confirmsDelete = true }
        } label: {
            Image(systemName: confirmsDelete ? "trash.fill" : "trash")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(confirmsDelete ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandControlStyle())
        .help(confirmsDelete ? "Click Again to Delete" : "Delete")
        .accessibilityLabel(confirmsDelete ? "Confirm Delete" : "Delete")
        .task(id: confirmsDelete) {
            guard confirmsDelete else { return }
            try? await Task.sleep(for: NoteIsland.deleteConfirmation)
            guard !Task.isCancelled else { return }
            confirmsDelete = false
        }
    }
}

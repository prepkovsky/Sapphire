import SapphireCore
import SapphireWidgets
import SwiftUI

/// The setups Sapphire comes with, each as maps of its lock screen and desktop. Picking one shows it as an
/// imported setup is shown, to choose where to use it before anything changes.
struct SetupGallery: View {
    @Environment(\.dismiss) private var dismiss
    @State private var picked: BuiltInSetup?

    var body: some View {
        if let picked {
            SetupImport(setup: SetupSharing.received(picked.setup).setup, subtitle: picked.summary, symbol: picked.symbol,
                        color: picked.color, back: { self.picked = nil })
        } else {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start from a Setup")
                        .font(.title2.weight(.bold))
                    Text("Each one sets out widgets and a theme for your lock screen and desktop. Nothing changes until you've seen it and chosen where to use it.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                        ForEach(BuiltInSetup.all) { item in
                            SetupCard(item: item) { picked = item }
                        }
                    }
                    .padding(2)
                }
                .frame(height: 540)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(24)
            .frame(width: 760)
        }
    }
}

/// One setup: its icon, name and what it's for, over maps of its two surfaces.
private struct SetupCard: View {
    let item: BuiltInSetup
    let pick: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    WidgetIcon(symbol: item.symbol, color: item.color, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.setup.name)
                            .font(.headline)
                        Text(item.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2, reservesSpace: true)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(item.setup.surfaces, id: \.self) { surface in
                        if let layout = item.setup.layouts[surface] {
                            SetupMap(surface: surface, layout: layout)
                        }
                    }
                }
            }
            .padding(12)
            .background(.quaternary.opacity(isHovered ? 0.9 : 0.5), in: shape)
            .overlay(shape.strokeBorder(isHovered ? item.color.opacity(0.8) : .clear, lineWidth: 2))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .environment(\.editorStyle, .standard)
        .accessibilityLabel("\(item.setup.name): \(item.summary)")
    }
}

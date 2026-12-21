import SwiftUI
import SongcarveCore

enum CollectionEditorMode: Identifiable {
    case create(CollectionKind)
    case rename(SongCollection)

    var id: String {
        switch self {
        case .create(let kind): return "create-\(kind.rawValue)"
        case .rename(let collection): return "rename-\(collection.id.uuidString)"
        }
    }

    var kind: CollectionKind {
        switch self {
        case .create(let kind): return kind
        case .rename(let collection): return collection.kind
        }
    }

    var initialName: String {
        switch self {
        case .create: return ""
        case .rename(let collection): return collection.name
        }
    }
}

struct CollectionEditorSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let mode: CollectionEditorMode
    @State private var name = ""
    @State private var didLoad = false
    @FocusState private var focused: Bool

    private var isRename: Bool {
        if case .rename = mode { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: mode.kind.icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.brassBright)
                Text(isRename ? T("Renombrar") : TF("Nueva %@", T(mode.kind.titleKey).lowercased()))
                    .font(.decoDisplay(20))
                    .foregroundStyle(Theme.text)
                Spacer()
            }
            TextField(T("Nombre"), text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 11)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panelHi.opacity(0.8)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))
                .focused($focused)
                .onSubmit { save() }
            HStack {
                Spacer()
                Button(T("Cancelar")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(height: 34, corner: 9))
                    .keyboardShortcut(.cancelAction)
                Button(T("Guardar")) { save() }
                    .buttonStyle(PrimaryButtonStyle(height: 34, corner: 9))
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 390)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            name = mode.initialName
            DispatchQueue.main.async { focused = true }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch mode {
        case .create(let kind):
            model.createCollection(name: trimmed, kind: kind)
        case .rename(let collection):
            model.renameCollection(collection.id, to: trimmed)
        }
        dismiss()
    }
}

struct CollectionSidebarRow: View {
    @EnvironmentObject var model: AppModel
    let collection: SongCollection
    let selected: Bool
    let onRename: () -> Void
    let onDelete: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: collection.kind.icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(selected ? Theme.brassBright : (collection.kind == .folder ? Theme.amber : Theme.cyan))
                .frame(width: 14)
            Text(collection.name)
                .font(.system(size: 11.5, weight: selected ? .bold : .semibold))
                .foregroundStyle(selected ? Theme.text : Theme.text.opacity(0.88))
                .lineLimit(1)
            Spacer(minLength: 2)
            Text("\(collection.songIDs.count)")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textFaint)
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? AnyShapeStyle(Theme.accentSoft) : AnyShapeStyle(Theme.brass.opacity(hover ? 0.08 : 0)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(selected ? Theme.brass.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hover = $0 }
        .onTapGesture { model.selectCollection(collection.id) }
        .contextMenu {
            Button { onRename() } label: { Label(T("Renombrar"), systemImage: "pencil") }
            Button(role: .destructive) { onDelete() } label: { Label(T("Eliminar"), systemImage: "trash") }
        }
        .help(TF("%@ · %d canciones", T(collection.kind.titleKey), collection.songIDs.count))
    }
}

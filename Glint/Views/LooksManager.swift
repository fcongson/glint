import SwiftUI
import UniformTypeIdentifiers

/// SET → LOOK → Manage: every look in the order the picker shows them, to move, hide, rename, delete or import. It
/// takes the place of the SET pages, as the tool row editor does, and `onBack` returns to them.
struct LooksManager: View {
    let cam: CameraController
    let onBack: () -> Void
    @State private var choosingFile = false
    @State private var draft: LookDraft?
    @State private var isReading = false
    @State private var message: String?
    @State private var renaming: Look?
    @State private var newName = ""
    @State private var deleting: Look?

    private var library: LookLibrary { cam.looks.library }

    private static let fileTypes = [UTType(filenameExtension: "cube", conformingTo: .data) ?? .data, .plainText]

    var body: some View {
        // A sheet, not a page of SET: inside the viewfinder, the keyboard would squeeze the panel with the picture.
        list.sheet(isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } })) {
            if let draft {
                LookImportPanel(cam: cam, draft: draft) { self.draft = nil }
                    .padding(16)
                    .presentationDragIndicator(.visible)
            }
        }
        // Nothing here needs a live picture, so the camera rests to save battery.
        .onAppear { cam.setCovered(by: .looks, isShown: true) }
        .onDisappear { cam.setCovered(by: .looks, isShown: false) }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                header
                Text(note)
                    .glintFont(size: 11, relativeTo: .caption2)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
                if let message {
                    Text(message)
                        .glintFont(size: 11, relativeTo: .caption2)
                        .foregroundStyle(Color.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let looks = library.catalog.looks
                ForEach(Array(looks.enumerated()), id: \.element.id) { index, look in
                    row(look, index: index, count: looks.count)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: Self.fileTypes, onCompletion: picked)
        .alert("Rename look", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") { if let look = renaming { library.rename(look, to: newName) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete \(deleting?.name ?? "look")?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { look in
            Button("Delete", role: .destructive) { cam.looks.delete(look) }
        } message: { _ in
            Text("Photos you've already taken keep their look.")
        }
    }

    private var note: String {
        switch library.entitlement {
        case .locked: "Imported looks are saved, but need the unlock to use. Glint's own looks are always free."
        case .unlocked: "Import a .cube file from Files. Imported looks are saved here and used like any other."
        }
    }

    private var header: some View {
        HStack {
            Button(action: onBack) {
                Text("‹ Back").glintFont(size: 12, weight: .semibold).frame(minWidth: 44, minHeight: 36)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.amber)
            Spacer()
            Button {
                message = nil
                choosingFile = true
            } label: {
                Text(importTitle)
                    .glintFont(size: 12, weight: .semibold)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.white.opacity(canImport ? 1 : 0.35))
            .disabled(!canImport)
            .accessibilityIdentifier("importLook")
        }
    }

    private var canImport: Bool { library.canImport && !isReading }

    private var importTitle: String {
        if isReading { return "Reading…" }
        return library.entitlement == .locked ? "Unlock to import" : "Import look…"
    }

    private func picked(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        isReading = true
        Task {
            do {
                draft = try await LookImporter.load(from: url)
            } catch let error as LookImportError {
                message = error.message
            } catch {
                message = LookImportError.unreadable.message
            }
            isReading = false
        }
    }

    private func status(_ look: Look, hidden: Bool, locked: Bool) -> String {
        if locked { return "Locked, still saved. Unlock to use." }
        var text = look.summary
        if library.catalog.lockScreenIDs.contains(look.id) {
            let match = library.lockScreenDrift[look.id].map { ", " + LockScreenLooks.match(drift: $0) }
            text += ". On Lock Screen" + (match ?? "")
        }
        return hidden ? text + ". Hidden." : text
    }

    private func row(_ look: Look, index: Int, count: Int) -> some View {
        let hidden = library.catalog.isHidden(look), locked = !library.isUsable(look)
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(look.name).glintFont(size: 13, weight: .semibold).lineLimit(1)
                Text(status(look, hidden: hidden, locked: locked))
                    .glintFont(size: 10, relativeTo: .caption2)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(3)
            }
            .opacity(hidden || locked ? 0.6 : 1)
            Spacer(minLength: 4)
            iconButton("arrow.up", "Move \(look.name) up", enabled: index > 0) { library.move(look, to: index - 1) }
            iconButton("arrow.down", "Move \(look.name) down", enabled: index < count - 1) {
                library.move(look, to: index + 1)
            }
            iconButton(
                hidden ? "eye.slash" : "eye", hidden ? "Show \(look.name)" : "Hide \(look.name)",
                enabled: look != .neutral
            ) { library.setHidden(look, !hidden) }
            if look.kind == .imported { menu(look) }
        }
        .foregroundStyle(Color.white)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(minHeight: 48)
        .background(Color(white: 0.16).opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookRow-\(look.name)")
    }

    private func iconButton(_ symbol: String, _ label: String, enabled: Bool, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 34, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    private func menu(_ look: Look) -> some View {
        Menu {
            Button("Rename") {
                newName = look.name
                renaming = look
            }
            lockScreenToggle(look)
            Picker(
                InputSpace.heading,
                selection: Binding(get: { look.inputSpace }, set: { library.setInputSpace(look, $0) })
            ) {
                ForEach(InputSpace.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Button("Delete", role: .destructive) { deleting = look }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More for \(look.name)")
    }

    /// Greyed out once three are chosen, saying so, so nothing is swapped out unasked.
    private func lockScreenToggle(_ look: Look) -> some View {
        let isOn = library.catalog.lockScreenIDs.contains(look.id)
        let isFull = !isOn && !library.catalog.canAddToLockScreen
        return Toggle(
            isFull ? "Lock Screen (\(LookCatalog.maxOnLockScreen) already chosen)" : "Show on Lock Screen",
            isOn: Binding(get: { isOn }, set: { library.setOnLockScreen(look, $0) })
        )
        .disabled(isFull)
    }
}

/// The SET row that opens the manager: how many looks there are and how many are imported.
struct LooksSummary: View {
    let tile: SetMenu.Tile
    let library: LookLibrary
    let onOpen: () -> Void

    private var summary: String {
        let count = library.catalog.looks.count, imported = library.catalog.imports.count
        return imported == 0 ? "\(count) looks" : "\(count) looks, \(imported) imported"
    }

    var body: some View {
        SetRowFrame(tile: tile) {
            Button(action: onOpen) {
                HStack(spacing: 4) {
                    Text(summary)
                        .glintFont(size: 11, weight: .semibold)
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text("Manage ›")
                        .glintFont(size: 11, weight: .semibold)
                        .foregroundStyle(Color.amber)
                        .fixedSize()
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Color(white: 0.16).opacity(0.95), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tile.name)
            .accessibilityValue(summary)
            .accessibilityHint("Opens the looks, to import, reorder, hide or delete them.")
            .accessibilityIdentifier("manageLooks")
        }
    }
}

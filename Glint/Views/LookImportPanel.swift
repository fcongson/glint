import SwiftUI

/// The step after choosing a file: name the look, say what colour its table expects, and see it on a test picture
/// before it is saved. Choosing the wrong colour gives wrong colours with no error, so the picture is the check.
struct LookImportPanel: View {
    let cam: CameraController
    let draft: LookDraft
    let onClose: () -> Void
    @State private var name: String
    @State private var space: InputSpace
    @State private var original: CGImage?
    @State private var result: CGImage?
    @State private var message: String?

    init(cam: CameraController, draft: LookDraft, onClose: @escaping () -> Void) {
        self.cam = cam
        self.draft = draft
        self.onClose = onClose
        _name = State(initialValue: draft.name)
        _space = State(initialValue: draft.inputSpace)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button(action: onClose) {
                        Text("Cancel").glintFont(size: 12, weight: .semibold).frame(minWidth: 44, minHeight: 36)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.amber)
                    Spacer()
                    Button(action: save) {
                        Text("Save look")
                            .glintFont(size: 12, weight: .semibold)
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 36)
                            .background(Color.amber, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("saveLook")
                }
                TextField("Name", text: $name)
                    .glintFont(size: 14, weight: .semibold)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(Color(white: 0.16).opacity(0.95), in: Capsule())
                    .accessibilityLabel("Look name")
                    .accessibilityIdentifier("lookName")
                spaceChoice
                Text(space.explanation)
                    .glintFont(size: 11, relativeTo: .caption2)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    picture(original, "Before")
                    picture(result, "After")
                }
                if let message {
                    Text(message).glintFont(size: 11, relativeTo: .caption2).foregroundStyle(Color.amber)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { original = LookPreview.original() }
        .task(id: space) { result = await LookPreview.applying(draft.table, in: space) }
    }

    /// A row each, not a segmented switch: the names are too long to sit side by side, more so in large text.
    private var spaceChoice: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(InputSpace.heading)
                .glintFont(size: 12, weight: .semibold)
                .foregroundStyle(Color.white)
                .accessibilityHidden(true)  // the group's label
            ForEach(InputSpace.allCases, id: \.self) { option in
                let selected = option == space
                Button {
                    space = option
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Color.amber : Color.white.opacity(0.5))
                        Text(option.name).foregroundStyle(Color.white).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .glintFont(size: 13, weight: .semibold)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InputSpace.heading)
    }

    private func picture(_ image: CGImage?, _ title: String) -> some View {
        VStack(spacing: 4) {
            Group {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    Color(white: 0.12).frame(height: 90)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("\(title): a test picture")
            Text(title.uppercased())
                .glintFont(size: 10, weight: .semibold)
                .foregroundStyle(Color.white.opacity(0.7))
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private func save() {
        do {
            let look = try cam.looks.library.importLook(draft, name: name, inputSpace: space)
            cam.looks.select(look)
            AccessibilityNotification.Announcement("\(look.name) imported").post()
            onClose()
        } catch let error as LookImportError {
            message = error.message
        } catch {
            message = LookImportError.couldNotSave.message
        }
    }
}

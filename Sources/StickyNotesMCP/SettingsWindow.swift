import AppKit
import SwiftUI

/// Where the user makes the note their own. The note itself shows every change at once.
@MainActor
final class SettingsWindow {
    private let settings: Settings
    private let api: APIControl
    private let onPlace: () -> Void
    private var window: NSWindow?

    init(settings: Settings, api: APIControl, onPlace: @escaping () -> Void) {
        self.settings = settings
        self.api = api
        self.onPlace = onPlace
    }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings, api: api, onPlace: onPlace))
            let window = NSWindow(contentViewController: host)
            window.title = "Sticky Notes MCP Settings"
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(CGSize(width: 460, height: 640))
            window.contentMinSize = CGSize(width: 420, height: 360)
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    var isOpen: Bool { window?.isVisible == true }
}

struct SettingsView: View {
    @Bindable var settings: Settings
    private let api: APIControl
    private let onPlace: () -> Void
    @State private var startsAtLogin = LoginItem.isOn
    @State private var problem: String?
    @State private var player: Player

    init(settings: Settings, api: APIControl, onPlace: @escaping () -> Void = {}) {
        self.settings = settings
        self.api = api
        self.onPlace = onPlace
        _player = State(initialValue: Player(settings: settings))
    }

    var body: some View {
        Form {
            Section("Note") {
                Picker("Where it lives", selection: $settings.place) {
                    ForEach(Place.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .onChange(of: settings.place) { onPlace() }
                Text(settings.place.explanation).font(.callout).foregroundStyle(.secondary)
                Toggle("Start when I log in", isOn: Binding { startsAtLogin } set: { setLogin($0) })
                if let problem { Text(verbatim: problem).font(.callout).foregroundStyle(.secondary) }
                if LoginItem.needsApproval {
                    Text("macOS is waiting for you to allow this in System Settings, under Login Items.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Toggle(isOn: $settings.continuesAfterApprove) {
                    Text("Continue after approve")
                    Text("Approving a question also tells the agent to go ahead.")
                }
            }
            Section("Style") {
                Choices(title: "Ready-made", choices: Preset.allCases, choice: preset, name: \.title) {
                    PaperSample(look: $0.applied(to: settings.look), ruling: .plain, hasPin: true)
                }
                Picker("Letters", selection: $settings.look.lettering) {
                    ForEach(Lettering.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Section("Paper") {
                Swatches(title: "Color", choices: Look.papers, choice: $settings.look.paper)
                Choices(title: "Type", choices: Ruling.allCases, choice: Binding($settings.look.ruling), name: \.title) { PaperSample(look: settings.look, ruling: $0) }
            }
            Section("Pin and pen") {
                Swatches(title: "Pin", choices: Look.pins, choice: $settings.look.pin)
                Swatches(title: "Pen", choices: Look.pens, choice: $settings.look.pen)
                if settings.look.pen != settings.look.penTint {
                    Text("This pen is hard to read on this paper, so the note uses a stronger shade of it.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Creature") {
                Choices(title: "Kind", choices: Creature.allCases, choice: Binding(kind), name: \.title) { CreatureSample(look: settings.look, creature: $0) }
                if settings.look.creature != .none {
                    TextField("Name", text: Binding { settings.look.name } set: { settings.look.name = String($0.prefix(Look.longestName)) })
                    Swatches(title: "Fur", choices: Look.furs, choice: $settings.look.fur)
                    Picker("Wears", selection: $settings.look.outfit) {
                        ForEach(Outfit.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
            Section("Sound") {
                Toggle("Play sounds", isOn: $settings.hasSound)
                Slider(value: $settings.volume, in: 0...1) { Text("Volume") } onEditingChanged: { isMoving in
                    if !isMoving { player.play(.arrive) }
                }
                .disabled(!settings.hasSound)
            }
            Section("REST API") {
                Toggle(isOn: $settings.hasAPI) {
                    Text("Let my scripts use the note")
                    Text("Only programs on this Mac that have the token can add, read and close items. They can't approve any.")
                }
                .onChange(of: settings.hasAPI) { api.apply() }
                switch api.status {
                case .off, .starting: EmptyView()
                case .on(let port):
                    LabeledContent("Address") { Text(verbatim: "http://127.0.0.1:\(port)/v1").textSelection(.enabled) }
                    LabeledContent("Token") {
                        Button("Copy") {
                            guard let token = api.readToken() else { return }
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(token, forType: .string)
                        }
                        Button("Make a new one") { api.renewToken() }
                            .help("Programs that have the old token can't use the note anymore.")
                    }
                case .failed(let problem): Text(verbatim: problem).font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Use the original look") { settings.look = Look() }.disabled(settings.look == Look())
            }
        }
        .formStyle(.grouped)
        .onAppear { startsAtLogin = LoginItem.isOn }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // It may have been changed in System Settings.
            startsAtLogin = LoginItem.isOn
        }
    }

    /// Another kind comes in its own color, unless the user has chosen one.
    private var kind: Binding<Creature> {
        Binding { settings.look.creature } set: { next in
            var look = settings.look
            if look.fur == look.creature.fur || look.creature == .none { look.fur = next.fur }
            look.creature = next
            settings.look = look
        }
    }

    private var preset: Binding<Preset?> {
        Binding { settings.look.preset } set: { if let next = $0 { settings.look = next.applied(to: settings.look) } }
    }

    private func setLogin(_ isOn: Bool) {
        do {
            try LoginItem.set(isOn)
            problem = nil
        } catch {
            problem = "This couldn't be changed: \(error.localizedDescription)"
        }
        settings.hasSetLogin = true
        startsAtLogin = LoginItem.isOn
    }
}

/// A row of colors, and a well for any other.
private struct Swatches: View {
    let title: String
    let choices: [Tint]
    @Binding var choice: Tint

    var body: some View {
        LabeledContent(title) {
            HStack(alignment: .top, spacing: 7) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(stride(from: 0, to: choices.count, by: Self.inRow)), id: \.self) { start in
                        HStack(spacing: 7) {
                            ForEach(choices[start..<min(start + Self.inRow, choices.count)], id: \.self) { swatch($0) }
                        }
                    }
                }
                ColorPicker(title, selection: Binding { choice.color } set: { if let tint = Tint($0) { choice = tint } }, supportsOpacity: false)
                    .labelsHidden()
                    .help("Any other color")
            }
        }
    }

    private static let inRow = 8

    private func swatch(_ tint: Tint) -> some View {
        Button { choice = tint } label: {
            Circle().fill(tint.color)
                .overlay { Circle().strokeBorder(.primary.opacity(0.22), lineWidth: 0.5) }
                .frame(width: 19, height: 19)
                .padding(3)
                .overlay { if tint == choice { Circle().strokeBorder(Color.accentColor, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(title) \((choices.firstIndex(of: tint) ?? 0) + 1) of \(choices.count)"))
        .accessibilityAddTraits(tint == choice ? .isSelected : [])
    }
}

/// A row of pictures to choose from.
private struct Choices<Choice: Hashable, Sample: View>: View {
    let title: String
    let choices: [Choice]
    /// Nil if none of them is chosen.
    @Binding var choice: Choice?
    let name: (Choice) -> String
    @ViewBuilder let sample: (Choice) -> Sample

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            HStack(spacing: 6) {
                ForEach(choices, id: \.self) { option in
                    Button { choice = option } label: {
                        VStack(spacing: 4) {
                            sample(option).frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(option == choice ? Color.accentColor : .primary.opacity(0.15), lineWidth: option == choice ? 2.5 : 0.5)
                                }
                            Text(verbatim: name(option)).font(.caption)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: name(option)))
                    .accessibilityAddTraits(option == choice ? .isSelected : [])
                }
            }
        }
    }
}

private struct PaperSample: View {
    let look: Look
    let ruling: Ruling
    var hasPin = false

    var body: some View {
        if let picture {
            Image(decorative: picture, scale: 2).background(.secondary.opacity(0.3))
        } else {
            look.paper.color
        }
    }

    private var picture: CGImage? {
        var look = look
        look.ruling = ruling
        var sheet = Sheet(look)
        sheet.view = SIMD2(58, 58)
        sheet.origin = SIMD2(-14, -36)
        sheet.size = SIMD2(400, 400)
        if hasPin {
            sheet.origin = SIMD2(-171, 12)
            sheet.hasPin = 1
        }
        return PaperRenderer.shared?.picture(of: sheet)
    }
}

private struct CreatureSample: View {
    let look: Look
    let creature: Creature

    var body: some View {
        if creature == .none {
            Color.primary.opacity(0.05).overlay { Image(systemName: "nosign").foregroundStyle(.secondary) }
        } else if let picture {
            look.paper.color.overlay { Image(decorative: picture, scale: 1).resizable().scaledToFit() }
        } else {
            look.paper.color
        }
    }

    private var picture: CGImage? {
        var look = look
        if look.creature != creature, look.fur == look.creature.fur || look.creature == .none { look.fur = creature.fur }
        look.creature = creature
        // Tall enough for a bunny's ears and a party hat.
        let size = CGSize(width: 72, height: 72)
        let plush = Performer(home: .zero, isStanding: true).plush(look, view: size, feet: CGPoint(x: 36, y: 67), scale: 2)
        return PaperRenderer.shared?.picture(of: plush)
    }
}

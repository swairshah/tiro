import AppKit
import ServiceManagement
import SwiftUI
import TiroCore

@MainActor
final class SettingsModel: ObservableObject {
    let keeper: Keeper
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var granted: Set<Permission> = []
    @Published var cli: CommandLineTool.State = CommandLineTool.state
    @Published var cliProblem: String?
    /// Settings is recording a chord: the gesture must not fire meanwhile.
    var onRecording: (Bool) -> Void = { _ in }
    /// System Settings is about to open: Tiro's own windows get out of its way.
    var onAllow: () -> Void = {}

    func allow(_ permission: Permission) {
        onAllow()
        permission.allow()
    }

    init(keeper: Keeper) {
        self.keeper = keeper
        refresh()
    }

    func refresh() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        let now = Set(Permission.allCases.filter(\.isGranted))
        if now != granted { granted = now }
        cli = CommandLineTool.state
    }

    func setLaunchAtLogin(_ on: Bool) {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { NSLog("[Tiro] launch at login: \(error)") }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = keeper.library.root
        panel.prompt = "Use for notes"
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { keeper.use(folder: url) }
        objectWillChange.send()
    }

    func installCLI() {
        do {
            try CommandLineTool.install()
            cliProblem = nil
        } catch { cliProblem = error.localizedDescription }
        cli = CommandLineTool.state
    }
}

/// The `tiro` command, which lives inside the app and is linked from a folder on the PATH.
enum CommandLineTool {
    enum State: Equatable { case installed(String), missing }

    static var bundled: URL? { Bundle.main.url(forResource: "tiro", withExtension: nil, subdirectory: "bin") }

    private static let folders = ["/opt/homebrew/bin", "/usr/local/bin"]

    static var state: State {
        for folder in folders where FileManager.default.isExecutableFile(atPath: folder + "/tiro") { return .installed(folder + "/tiro") }
        return .missing
    }

    static func install() throws {
        guard let tool = bundled else { throw CocoaError(.fileNoSuchFile) }
        let fm = FileManager.default
        guard let folder = folders.first(where: { fm.isWritableFile(atPath: $0) }) else {
            throw NSError(domain: "Tiro", code: 1, userInfo: [NSLocalizedDescriptionKey: "Can't write to \(folders.joined(separator: " or "))."])
        }
        let link = folder + "/tiro"
        // Only ever replace a link of our own, never someone's file.
        if let target = try? fm.destinationOfSymbolicLink(atPath: link) {
            guard target.hasSuffix("/bin/tiro") else {
                throw NSError(domain: "Tiro", code: 2, userInfo: [NSLocalizedDescriptionKey: "\(link) already points somewhere else."])
            }
            try fm.removeItem(atPath: link)
        }
        try fm.createSymbolicLink(atPath: link, withDestinationPath: tool.path)
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var preferences = Preferences.shared
    let close: () -> Void

    static let size = CGSize(width: 450, height: 640)
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Settings").font(.system(size: 20, weight: .semibold)).tracking(-0.2).foregroundStyle(Ink.primary)
                Spacer()
                IconButton(symbol: "xmark", help: "Close", size: 24, glyph: 10, tint: Ink.faint, action: close)
            }
            .padding(.horizontal, 32)
            .padding(.top, 26)
            .padding(.bottom, 18)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 34) {
                    section("Keys") {
                        HStack(alignment: .center) {
                            RowText(title: "Take a note", detail: "Press together and let go. Twice saves. Drag first to clip part of the screen.")
                            Spacer(minLength: 12)
                            ChordRecorder(chord: $preferences.chord, onRecording: model.onRecording)
                        }
                    }
                    section("With each note") {
                        ToggleRow(title: "Keep a picture of the page", isOn: $preferences.keepPicture)
                        ToggleRow(title: "Keep the page's words", detail: "So a search finds a note by what you were reading. Read on this Mac.", isOn: $preferences.keepText)
                        ToggleRow(title: "Ask the browser for the page",
                                  detail: "The article as you see it, signed in (X, paywalls), with its author and date. Needs “Allow JavaScript from Apple Events” in the browser's Develop menu.", isOn: $preferences.askBrowser)
                        ToggleRow(title: "Talk into the note with Hearsay",
                                  detail: "While a note is open, hold Hearsay's key (Right Option) and what you say goes into the note, not where you're typing.",
                                  isOn: $preferences.dictateWithHearsay)
                    }
                    section("Library") {
                        HStack(alignment: .center) {
                            RowText(title: "Appearance")
                            Spacer(minLength: 12)
                            Choice(options: Preferences.Appearance.allCases, title: \.rawValue, selection: $preferences.appearance)
                        }
                        HStack(alignment: .center) {
                            RowText(title: "Text size", detail: "Notes and pages in the library.")
                            Spacer(minLength: 12)
                            Choice(options: Preferences.TextSize.allCases, title: \.rawValue, selection: $preferences.textSize)
                        }
                        HStack(spacing: 6) {
                            RowText(title: "Notes folder", detail: displayPath(model.keeper.library.root), isPath: true)
                            Spacer(minLength: 8)
                            QuietButton(title: "Change…", action: model.chooseFolder)
                            QuietButton(title: "Open") { NSWorkspace.shared.open(model.keeper.library.root) }
                        }
                        HStack(spacing: 6) {
                            switch model.cli {
                            case .installed(let path):
                                RowText(title: "Command line", detail: "\(path). Try: tiro search, tiro day")
                            case .missing:
                                RowText(title: "Command line", detail: model.cliProblem ?? "Lets you, or an agent, search your notes from a terminal.")
                                Spacer(minLength: 8)
                                QuietButton(title: "Install", action: model.installCLI)
                            }
                        }
                        ToggleRow(title: "Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    }
                    section("Permissions") {
                        ForEach(Permission.allCases) { permission in
                            HStack(spacing: 12) {
                                RowText(title: permission.title, detail: permission.why)
                                Spacer(minLength: 8)
                                PermissionState(granted: model.granted.contains(permission)) { model.allow(permission) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
        }
        .onReceive(tick) { _ in model.refresh() }
    }

    private func section<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.faint)
            VStack(alignment: .leading, spacing: 16) { content() }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }
}

/// A few choices side by side, the chosen one raised.
private struct Choice<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button { withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { selection = option } } label: {
                    Text(title(option))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selection == option ? Ink.primary : Ink.secondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background {
                            if selection == option {
                                Capsule().fill(Ink.card).shadow(color: .black.opacity(0.12), radius: 2.5, y: 1).matchedGeometryEffect(id: "app", in: space)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Ink.fill))
        .fixedSize()
    }
}

/// Click, then hold the modifiers you want together and let go.
private struct ChordRecorder: View {
    @Binding var chord: ModifierKeys
    let onRecording: (Bool) -> Void
    @State private var recording = false
    @State private var held: ModifierKeys = []
    @State private var most: ModifierKeys = []
    @State private var monitor: Any?

    var body: some View {
        Button { recording ? stop() : start() } label: {
            Group {
                if recording, held.isEmpty, most.isEmpty {
                    Text("hold two keys…").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary).frame(height: 22)
                } else {
                    KeyChips(keys: (recording ? most : chord).names, pressed: recording && !held.isEmpty)
                }
            }
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(recording ? Ink.well.opacity(0.35) : Ink.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .help("Click to change. Two or more of ⌃ ⌥ ⇧ ⌘ fn, left and right told apart.")
        .fixedSize()
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        held = []
        most = []
        onRecording(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            if event.type == .keyDown {
                if event.keyCode == 53 { stop() }
                return nil
            }
            held = ModifierKeys(flags: UInt64(event.modifierFlags.rawValue))
            most.formUnion(held)
            // One key alone is far too easy to press by accident.
            if held.isEmpty {
                if most.count >= 2 { chord = most }
                most.count >= 2 ? stop() : (most = [])
            }
            return event
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onRecording(false)
    }
}

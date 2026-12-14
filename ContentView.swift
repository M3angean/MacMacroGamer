import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var permissions = PermissionsManager()
    @StateObject private var recorder = MacroRecorder()
    @StateObject private var player = MacroPlayer()

    @State private var profileName = "My Macro"
    @State private var repeatOption = RepeatOption.once
    @State private var speed: Double = 1.0
    @State private var recordMouseMovement = false
    @State private var triggerKey = TriggerKey.f11
    @State private var statusMessage = "Ready."

    enum RepeatOption: Int, CaseIterable, Identifiable, Hashable {
        case once = 1
        case five = 5
        case ten = 10
        case infinite = 0

        var id: Int { rawValue }
        var label: String {
            switch self {
            case .once: return "1"
            case .five: return "5"
            case .ten: return "10"
            case .infinite: return "∞"
            }
        }
        var count: Int { rawValue }
    }

    enum TriggerKey: UInt16, CaseIterable, Identifiable, Hashable {
        case f10 = 109
        case f11 = 103
        case f13 = 116

        var id: UInt16 { rawValue }
        var label: String {
            switch self {
            case .f10: return "F10"
            case .f11: return "F11"
            case .f13: return "F13"
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            if !permissions.isTrusted {
                permissionBanner
            }
            if !recorder.lastError.isEmpty {
                Text(recorder.lastError)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            profileHeader
            transportControls
            eventList

            footer
        }
        .padding()
        .onAppear {
            permissions.refresh(prompt: true)
            player.triggerKeyCode = triggerKey.rawValue
            primePlayer()
        }
        .onChange(of: recordMouseMovement) { recorder.setRecordMouseMovement($0) }
        .onChange(of: triggerKey) { player.triggerKeyCode = $0.rawValue }
        .onChange(of: repeatOption) { _ in primePlayer() }
        .onChange(of: speed) { _ in primePlayer() }
        .onReceive(recorder.$events) { _ in primePlayer() }
    }

    // MARK: - Permission banner

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Accessibility permission required", systemImage: "lock.shield")
                .font(.headline)
            Text("MacMacroGamer needs Accessibility access to record and replay global keyboard and mouse events from any app.")
                .font(.callout)
            HStack {
                Button("Open System Settings…") { permissions.openAccessibilitySettings() }
                    .buttonStyle(.borderedProminent)
                Button("Refresh Status") { permissions.refresh() }
                    .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Profile header

    private var profileHeader: some View {
        HStack(spacing: 10) {
            Text("Profile")
                .font(.headline)
            TextField("Name", text: $profileName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
            Spacer()
            Button("Save…") { saveProfile() }
            Button("Load…") { loadProfile() }
        }
    }

    // MARK: - Transport controls

    private var transportControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                recordButton
                playButton

                Divider().frame(height: 22)

                Picker("Repeat", selection: $repeatOption) {
                    ForEach(RepeatOption.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
                .help("How many times to loop the macro (∞ = until stopped)")

                Picker("Speed", selection: $speed) {
                    Text("0.5×").tag(0.5)
                    Text("1.0×").tag(1.0)
                    Text("1.5×").tag(1.5)
                    Text("2.0×").tag(2.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                .help("Playback speed multiplier")
            }

            HStack(spacing: 14) {
                Toggle(isOn: $recordMouseMovement) {
                    Text("Record Mouse Movement")
                }
                .toggleStyle(.checkbox)

                Text("Trigger:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Trigger", selection: $triggerKey) {
                    ForEach(TriggerKey.allCases) { key in
                        Text(key.label).tag(key)
                    }
                }
                .labelsHidden()
                .frame(width: 70)
                .help("Global hotkey that starts/stops playback from any app")

                Text("Stop anywhere: F12 or Esc")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()
            }
        }
        .padding(10)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private var recordButton: some View {
        Group {
            if recorder.isRecording {
                Button {
                    recorder.stop()
                    statusMessage = "Recording stopped."
                } label: {
                    Label("Stop Recording", systemImage: "stop.circle.fill")
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    recorder.start()
                    statusMessage = recorder.isRecording
                        ? "Recording… type/click what you want to macro, then press Stop Recording."
                        : "Could not start recording. Check the permission banner."
                } label: {
                    Label("Record", systemImage: "record.circle")
                }
                .buttonStyle(.bordered)
            }
        }
        .disabled(!permissions.isTrusted || player.isPlaying)
    }

    private var playButton: some View {
        Group {
            if player.isPlaying {
                Button {
                    player.stopPlayback()
                    statusMessage = "Playback stopped."
                } label: {
                    Label("Stop Playback", systemImage: "stop.circle.fill")
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    primePlayer()
                    player.play(events: recorder.events,
                                repeatCount: repeatOption.count,
                                speed: speed)
                    statusMessage = "Playing. \(triggerKey.label) toggles, F12/Esc stops."
                } label: {
                    Label("Play", systemImage: "play.circle")
                }
                .buttonStyle(.bordered)
                .disabled(recorder.events.isEmpty || recorder.isRecording || !permissions.isTrusted)
            }
        }
    }

    // MARK: - Event list

    private var eventList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Events (\(recorder.events.count))", systemImage: "list.bullet")
                    .font(.headline)
                Spacer()
                Button("Insert Delay…") { insertDelay() }
                Button("Clear All") { recorder.clear() }
                    .disabled(recorder.isRecording || recorder.events.isEmpty)
            }
            .padding(.bottom, 4)

            Table(recorder.events) {
                TableColumn("Step") { event in
                    Text("\(index(of: event))")
                        .foregroundStyle(.secondary)
                }
                .width(46)

                TableColumn("Action") { event in
                    Text(event.actionDescription)
                }
                .width(minimum: 220)

                TableColumn("Delay (ms)") { event in
                    TextField("0",
                              value: Binding(
                                get: { (event.delay * 1000).rounded() },
                                set: { newValue in updateDelay(for: event, milliseconds: newValue) }
                              ),
                              format: .number.precision(.fractionLength(0))
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 84)
                    .disabled(recorder.isRecording)
                }
                .width(minimum: 110)
            }
            .frame(minHeight: 260)

            Text("Tip: edit the delay cell inline; right-click a row to delete that step.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contextMenu(forSelectionType: MacroEvent.ID.self) { ids in
            if ids.count == 1, let id = ids.first {
                Button("Delete Step", role: .destructive) { delete(eventID: id) }
            }
        }
    }

    private func index(of event: MacroEvent) -> Int {
        (recorder.events.firstIndex { $0.id == event.id }).map { $0 + 1 } ?? 0
    }

    private func updateDelay(for event: MacroEvent, milliseconds: Double) {
        guard let idx = recorder.events.firstIndex(where: { $0.id == event.id }) else { return }
        recorder.events[idx].delay = max(0, milliseconds) / 1000.0
    }

    private func insertDelay() {
        recorder.events.append(MacroEvent(type: .delay, delay: 0.5))
    }

    private func delete(eventID: UUID) {
        if let idx = recorder.events.firstIndex(where: { $0.id == eventID }) {
            recorder.events.remove(at: idx)
        }
    }

    // MARK: - Footer / player sync

    private var footer: some View {
        HStack {
            if player.isPlaying {
                Image(systemName: "play.circle.fill")
                    .foregroundStyle(.green)
            }
            Text(statusMessage)
                .foregroundStyle(.secondary)
            Spacer()
            if permissions.isTrusted {
                Text("Accessibility: Granted ✓")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                Text("Accessibility: NOT granted")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func primePlayer() {
        player.primeProfile(events: recorder.events,
                            repeatCount: repeatOption.count,
                            speed: speed)
    }

    // MARK: - Save / Load

    private func saveProfile() {
        let profile = MacroProfile(name: profileName,
                                   events: recorder.events,
                                   repeatCount: repeatOption.count,
                                   speed: speed)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (profileName.isEmpty ? "Macro" : profileName) + ".json"
        panel.allowedContentTypes = [UTType.json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(profile)
            try data.write(to: url, options: .atomic)
            statusMessage = "Saved profile to \(url.lastPathComponent)."
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    private func loadProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let profile = try JSONDecoder().decode(MacroProfile.self, from: data)
            recorder.events = profile.events
            profileName = profile.name
            repeatOption = RepeatOption.allCases.min(by: {
                abs($0.count - profile.repeatCount) < abs($1.count - profile.repeatCount)
            }) ?? .once
            if let match = [0.5, 1.0, 1.5, 2.0].min(by: {
                abs($0 - profile.speed) < abs($1 - profile.speed)
            }) {
                speed = match
            }
            primePlayer()
            statusMessage = "Loaded profile \(url.lastPathComponent) (\(profile.events.count) events)."
        } catch {
            statusMessage = "Load failed: \(error.localizedDescription)"
        }
    }
}

import SwiftUI
import CoreAudio
import SpectraEQAudio
import SpectraEQCore
import UniformTypeIdentifiers

struct MenuBarLabel: View {
    @ObservedObject var state: AppState

    var body: some View {
        Image(systemName: state.engineState.isRunning && !state.settings.isBypassed
            ? "slider.vertical.3" : "slider.horizontal.below.rectangle")
            .accessibilityLabel(state.engineState.isRunning ? "SpectraEQ, running" : "SpectraEQ, stopped")
    }
}

/// The menu shown from the menu bar; everything needed without opening the window.
struct MenuBarContent: View {
    @ObservedObject var state: AppState
    var openWindow: () -> Void
    @ViewState private var query = ""
    @ViewState private var volume: Double?
    @ViewState private var adjustingVolume = false
    /// Task handle for the volume poller, only alive while this view is on screen.
    @State private var volumeTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(state.engineState.description) · \(state.selectedProfileName)")
                .font(.headline).lineLimit(2)
            if state.isOnBattery || state.lowPowerModeEnabled {
                HStack(spacing: 6) {
                    Image(systemName: state.lowPowerModeEnabled ? "battery.low" : "battery.75percent")
                        .font(.system(size: 10))
                    Text(state.lowPowerModeEnabled ? "Low Power Mode" : "On Battery")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(4)
                .background(Color.secondary.opacity(0.15), in: Capsule())
            }
            if let error = state.errorMessage { Text(error).foregroundStyle(.red) }
            HStack {
                Button(state.engineState.isRunning ? "Stop Equalising" : "Start Equalising") { state.toggleEngine() }
                Toggle("Bypass", isOn: $state.settings.isBypassed)
            }
            Divider()
            // MARK: Profiles
            VStack(alignment: .leading, spacing: 6) {
                Text("Load Profile").font(.headline)
                TextField("Search profiles", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .disabled(state.isLibraryLoading)
                if state.isLibraryLoading {
                    ProgressView("Loading profiles…")
                } else {
                    let profiles = menuProfiles(query: query)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(profiles) { profile in
                                Button { state.apply(profile: profile) } label: {
                                    HStack {
                                        Text(profile.name).lineLimit(1)
                                        Spacer()
                                        if state.settings.selectedProfileID == profile.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                            if profiles.isEmpty { Text("No profiles found").foregroundStyle(.secondary) }
                        }
                    }.frame(height: 140)
                }
                HStack {
                    Button("Import…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.plainText, .text]
                        panel.allowsOtherFileTypes = true
                        if panel.runModal() == .OK, let url = panel.url { state.importProfile(from: url) }
                    }
                    .controlSize(.small)
                    Spacer()
                    Button("Browse All…") { openWindow(); state.showsSettings = true }
                        .controlSize(.small)
                }
            }
            Divider()
            // MARK: Output
            Picker("Output", selection: Binding(
                get: { state.settings.followSystemDefaultDevice ? nil : state.settings.outputDeviceUID },
                set: { state.selectDevice(uid: $0) }
            )) { OutputDeviceOptions(state: state) }
            Picker("Input Source", selection: Binding(
                get: { state.settings.inputSourceUID },
                set: { state.selectInputSource(uid: $0) }
            )) { InputSourceOptions(state: state) }
            // MARK: Balance
            HStack {
                Text("Balance")
                Slider(value: $state.settings.balance, in: -1...1, step: 0.05)
                    .accessibilityLabel("Balance")
                Button("Center") { state.settings.balance = 0 }
            }
            // MARK: Volume
            HStack {
                Text("System volume")
                Slider(value: Binding(get: { volume ?? 0 }, set: { setVolume($0) }), in: 0...1, step: 0.01,
                       onEditingChanged: { adjustingVolume = $0 })
                    .disabled(volume == nil)
                    .accessibilityLabel("System volume")
                Text(volume.map { "\(Int(($0 * 100).rounded()))%" } ?? "Unavailable")
                    .monospacedDigit()
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 30, alignment: .trailing)
            }
            Divider()
            HStack {
                Button("Open SpectraEQ…", action: openWindow)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(14).frame(width: 360)
        .onAppear { startVolumePolling() }
        .onDisappear { volumeTask?.cancel(); volumeTask = nil }
    }

    /// Returns profiles grouped by category, flattened for the menu list.
    private func menuProfiles(query: String) -> [EQProfile] {
        if !query.isEmpty { return state.searchProfiles(query) }
        return state.profileGroups
            .filter { ["Built-in", "My Presets", "Imported"].contains($0.title) }
            .flatMap(\.profiles)
    }

    private func startVolumePolling() {
        volumeTask?.cancel()
        volumeTask = Task {
            while !Task.isCancelled {
                if !adjustingVolume { refreshVolume() }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func refreshVolume() {
        let current = (try? AudioDeviceManager.defaultOutputDeviceID())
            .flatMap { AudioDeviceManager.volume(of: $0) }.map(Double.init)
        if current != volume { volume = current }
    }

    private func setVolume(_ value: Double) {
        do {
            let device = try AudioDeviceManager.defaultOutputDeviceID()
            try AudioDeviceManager.setVolume(Float(value), of: device)
            volume = value
        } catch {
            refreshVolume()
            state.errorMessage = "Could not change system volume: \(error.localizedDescription)"
        }
    }
}

struct OutputDeviceOptions: View {
    @ObservedObject var state: AppState

    var body: some View {
        Text("System Default").tag(String?.none)
        ForEach(state.devices) { device in
            Text(device.displayName + (device.isBluetooth ? " (Bluetooth)" : "")).tag(String?.some(device.uid))
        }
        if let uid = state.settings.outputDeviceUID, !state.devices.contains(where: { $0.uid == uid }) {
            Text("Selected device (not connected)").tag(String?.some(uid))
        }
    }
}

struct InputSourceOptions: View {
    @ObservedObject var state: AppState

    var body: some View {
        Text("None").tag(String?.none)
        ForEach(state.inputDevices) { device in
            Text(device.displayName + (device.isBluetooth ? " (Bluetooth)" : "")).tag(String?.some(device.uid))
        }
        if let uid = state.settings.inputSourceUID, !state.inputDevices.contains(where: { $0.uid == uid }) {
            Text("Selected source (not connected)").tag(String?.some(uid))
        }
    }
}

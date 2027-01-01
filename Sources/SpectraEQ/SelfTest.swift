import AppKit
import SpectraEQCore
import SwiftUI

/// `SpectraEQ --self-test <dir>`: checks the window and background lifecycle and writes pictures of
/// the interface. It never opens an audio device and never saves settings.
@MainActor
enum SelfTest {
    static func run(delegate: AppDelegate, directory: URL) async {
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--balance-restart"), index + 1 < CommandLine.arguments.count {
            exit(BalanceRestartSelfTest.run(directory: directory, phase: CommandLine.arguments[index + 1]) ? 0 : 1)
        }
        #endif
        var failed = false
        func check(_ condition: Bool, _ name: String) {
            print("\(condition ? "PASS" : "FAIL")  \(name)")
            if !condition { failed = true }
        }
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func snapshot(_ name: String) {
            guard let view = delegate.window?.contentView,
                  let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent(name))
        }

        let state = delegate.state
        delegate.showMainWindow()
        check(!state.isMetering, "metering stays paused while the engine is stopped")
        for _ in 0..<50 where state.isLibraryLoading { await wait(0.1) }
        check(state.libraryProfileCount > 8_000, "profile catalogue loads in the app")
        if let profile = state.searchProfiles("HD 600").first { state.apply(profile: profile) }
        // `--theme <id>` lets the screenshots show any theme without changing the user's settings.
        if let flag = CommandLine.arguments.firstIndex(of: "--theme"), flag + 1 < CommandLine.arguments.count {
            state.settings.themeID = CommandLine.arguments[flag + 1]
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--finish"), flag + 1 < CommandLine.arguments.count,
           let finish = Faceplate(rawValue: CommandLine.arguments[flag + 1]) {
            state.settings.faceplate = finish
        }
        state.feedSelfTestAudio()
        await wait(1)
        check(delegate.window?.isVisible == true, "window opens")
        check(state.selectedProfileName.contains("HD 600"), "loaded profile keeps its name")
        check(NSApp.activationPolicy() == .regular, "Dock icon shows while the window is open")
        snapshot("main.png")
        if CommandLine.arguments.contains("--controls"), let window = delegate.window {
            let passed = await ControlTest.run(window: window, state: state)
            snapshot("controls.png")
            fflush(stdout)
            exit(passed && !failed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--menu-controls") {
            let host = NSHostingView(rootView: MenuBarContent(state: state, openWindow: {}))
            let size = host.fittingSize
            let panel = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = host
            panel.center()
            panel.makeKeyAndOrderFront(nil)
            await wait(1)
            if let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: image)
                try? image.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("menu.png"))
            }
            check(panel.isVisible && host.bounds.width >= 360 && host.bounds.height > 0, "menu controls render in a window")
            func click(_ x: CGFloat, _ y: CGFloat) async {
                let point = NSPoint(x: x, y: host.bounds.height - y)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
                await wait(0.3)
            }
            // shortcut: points assume the default menu layout, update them when the layout changes.
            await click(30, 151)
            check(state.selectedProfileName == "Flat", "menu profile selection applies a preset")
            state.settings.balance = 0.5
            await click(315, 364)
            check(state.settings.balance == 0, "menu balance center control works")
            func popup(in view: NSView) -> NSPopUpButton? {
                if let popup = view as? NSPopUpButton { return popup }
                return view.subviews.lazy.compactMap { popup(in: $0) }.first
            }
            if let device = state.devices.first, let output = popup(in: host),
               let item = output.item(at: 1), let action = item.action {
                _ = NSApp.sendAction(action, to: item.target, from: item)
                await wait(0.3)
                check(state.settings.outputDeviceUID == device.uid && !state.settings.followSystemDefaultDevice,
                      "menu output selection updates routing")
            } else if state.devices.isEmpty {
                print("SKIP  menu output selection [no output device]")
            } else {
                check(false, "menu output selection is available")
            }
            panel.close()
        }
        state.showsSettings = true
        await wait(0.6)
        snapshot("settings.png")
        state.showsSettings = false

        state.settings.hideDockIconInBackground = true
        delegate.window?.performClose(nil)
        await wait(0.5)
        check(delegate.window == nil, "closing releases the window")
        check(NSApp.isRunning, "app keeps running in the background")
        check(NSApp.activationPolicy() == .accessory, "Dock icon hides in the background")
        check(!state.isMetering, "metering pauses in the background")
        check(NSApp.windows.contains { String(describing: type(of: $0)).contains("StatusBar") },
              "menu bar item is present")

        _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        await wait(0.5)
        check(delegate.window?.isVisible == true, "reopening restores the window")
        check(state.isMetering, "metering resumes")

        delegate.window?.miniaturize(nil)
        await wait(1.5)
        check(delegate.window?.isMiniaturized == true && !state.isMetering, "minimising to the Dock works")

        state.settings.hideDockIconInBackground = false
        delegate.showMainWindow()
        await wait(1)
        delegate.window?.performClose(nil)
        await wait(0.5)
        check(NSApp.activationPolicy() == .regular, "Dock icon can be kept in the background")
        fflush(stdout)
        exit(failed ? 1 : 0)
    }
}

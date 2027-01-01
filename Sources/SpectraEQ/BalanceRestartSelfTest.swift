#if DEBUG
import Foundation
import SpectraEQAudio

enum BalanceRestartSelfTest {
    static func run(directory: URL, phase: String) -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier,
              bundleID.hasPrefix("com.spectraeq.balance-selftest."),
              ProcessInfo.processInfo.environment["SPECTRA_STEREO_STATE"] == directory.appendingPathComponent("channels.txt").path else {
            print("FAIL  restart balance requires an isolated test bundle and simulated device")
            return false
        }
        let defaults = UserDefaults.standard
        defer {
            if phase.hasPrefix("restore") {
                defaults.removePersistentDomain(forName: bundleID)
                defaults.synchronize()
            }
        }
        let path = directory.appendingPathComponent("channels.txt")
        let pidPath = directory.appendingPathComponent("first-process.txt")
        do {
            if phase == "zero" || phase == "interrupt" {
                defaults.removePersistentDomain(forName: bundleID)
                try "0.8 0.4\n".write(to: path, atomically: true, encoding: .utf8)
                try String(ProcessInfo.processInfo.processIdentifier).write(to: pidPath, atomically: true, encoding: .utf8)
            } else if phase.hasPrefix("restore") {
                let pid = try String(contentsOf: pidPath, encoding: .utf8)
                guard pid != String(ProcessInfo.processInfo.processIdentifier) else { return false }
            } else { return false }

            if phase.hasPrefix("restore") { _ = AudioDeviceManager.volume(of: 0x7ffffffe) }
            try AudioDeviceManager.setVolume(phase.hasPrefix("restore") ? 0.6 : 0, of: 0x7ffffffe)
            let values = try String(contentsOf: path, encoding: .utf8).split(whereSeparator: \.isWhitespace).compactMap { Float($0) }
            let expected: [Float] = phase == "zero" ? [0, 0] : (phase == "restore" ? [0.6, 0.3] : [0, 0.6])
            let passed = values.count == 2 && zip(values, expected).allSatisfy { abs($0 - $1) < 0.0001 }
            print("\(passed ? "PASS" : "FAIL")  restart balance \(phase): \(values)")
            return passed
        } catch {
            print("FAIL  restart balance \(phase): \(error)")
            return false
        }
    }
}
#endif

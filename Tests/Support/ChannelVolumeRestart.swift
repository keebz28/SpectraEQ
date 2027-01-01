import Foundation
@testable import SpectraEQAudio

struct SimulatedDevice: Codable {
    var channels: [Float]
    var savedBalance: [Float]?
}

let file = URL(fileURLWithPath: CommandLine.arguments[1])
let phase = CommandLine.arguments[2]
var device = phase != "restore"
    ? SimulatedDevice(channels: [0.8, 0.4], savedBalance: nil)
    : try JSONDecoder().decode(SimulatedDevice.self, from: Data(contentsOf: file))
let resumedWithNonzeroVolume = phase == "restore" && device.channels.contains { $0 > 0 }

func persist() throws {
    try JSONEncoder().encode(device).write(to: file, options: .atomic)
}

try ChannelVolumeBalance.set(phase == "restore" ? 0.6 : 0, current: device.channels, saved: device.savedBalance, write: { index, value in
    device.channels[index] = value
    try persist()
    if (phase == "crash" && index == 1) || (phase == "crash-first" && index == 0) {
        print("PASS simulated termination after zeroing channels")
        exit(0)
    }
}, save: { ratio in
    device.savedBalance = ratio
    try persist()
})
try persist()
let expected: [Float] = phase == "zero" ? [0, 0] : (resumedWithNonzeroVolume ? [0, 0.6] : [0.6, 0.3])
guard device.channels == expected, phase == "zero" ? device.savedBalance == [1, 0.5] : device.savedBalance == nil else {
    fatalError("Incorrect state after \(phase): \(device)")
}
print("PASS simulated device \(phase): \(device.channels)")

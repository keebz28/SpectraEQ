import CoreAudio
import Testing
@testable import SpectraEQAudio

@Test func unavailableSystemVolumeIsNotWritable() {
    let unknown = AudioObjectID(kAudioObjectUnknown)
    #expect(AudioDeviceManager.volume(of: unknown) == nil)
    #expect(throws: (any Error).self) { try AudioDeviceManager.setVolume(.nan, of: unknown) }
    #expect(throws: (any Error).self) { try AudioDeviceManager.setVolume(0.5, of: unknown) }
}

@Test func channelVolumeRestoresBalanceAfterZero() {
    let saved = ChannelVolumeBalance.ratio(for: [0.8, 0.4])
    #expect(ChannelVolumeBalance.adjusted(to: 0, current: [0.8, 0.4], saved: nil) == [0, 0])
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0, 0], saved: saved) == [0.6, 0.3])
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0.2, 0.8], saved: saved) == [0.15, 0.6])
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0, 0], saved: nil) == [0.6, 0.6])
    #expect(ChannelVolumeBalance.ratio(for: [0, 0]) == nil)
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0, 0], saved: [0, 1]) == [0, 0.6])
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0, 0], saved: [.nan, 1]) == [0.6, 0.6])
}

@Test func failedChannelWriteRestoresOriginalLevels() {
    enum Failure: Error { case write }
    var levels: [Float] = [0.8, 0.4]
    var shouldFail = true
    #expect(throws: Failure.self) {
        try ChannelVolumeBalance.write([0, 0], restoring: levels) { index, value in
            if index == 1 && shouldFail { shouldFail = false; throw Failure.write }
            levels[index] = value
        }
    }
    #expect(levels == [0.8, 0.4])
}

@Test func channelVolumeOrchestrationSavesAndRestoresBalance() throws {
    var levels: [Float] = [0.8, 0.4]
    var saved: [Float]?
    try ChannelVolumeBalance.set(0, current: levels, saved: saved, write: { index, value in
        #expect(saved == [1, 0.5])
        levels[index] = value
    }, save: { saved = $0 })
    #expect(levels == [0, 0])
    #expect(saved == [1, 0.5])
    try ChannelVolumeBalance.set(0.6, current: levels, saved: saved, write: { index, value in
        levels[index] = value
    }, save: { saved = $0 })
    #expect(levels == [0.6, 0.3])
    #expect(saved == nil)
}

@Test func failedVolumeChangeDoesNotSaveBalance() {
    enum Failure: Error { case write }
    var saved: [Float]? = [0.2, 1]
    var shouldFail = true
    #expect(throws: Failure.self) {
        try ChannelVolumeBalance.set(0, current: [0.8, 0.4], saved: saved, write: { index, _ in
            #expect(saved == [1, 0.5])
            if index == 1 && shouldFail { shouldFail = false; throw Failure.write }
        }, save: { saved = $0 })
    }
    #expect(saved == [0.2, 1])
}

@Test func externalBalanceOverridesPendingZeroTransaction() {
    let saved: [Float] = [1, 0.5, 0.8, 0.4]
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0, 0.4], saved: saved) == [0, 0.6])
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0, 0.3], saved: saved) == [0, 0.6])
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: [0, 0], saved: saved) == [0.6, 0.3])
}

@Test func failedBalancePersistenceDoesNotChangeVolume() {
    enum Failure: Error { case save }
    var wrote = false
    #expect(throws: Failure.self) {
        try ChannelVolumeBalance.set(0, current: [0.8, 0.4], saved: nil, write: { _, _ in
            wrote = true
        }, save: { _ in throw Failure.save })
    }
    #expect(!wrote)
}

@Test func incompleteVolumeRollbackKeepsRecoveryTransaction() {
    enum Failure: Error { case write }
    var levels: [Float] = [0.8, 0.4]
    var saved: [Float]?
    #expect(throws: Failure.self) {
        try ChannelVolumeBalance.set(0, current: levels, saved: saved, write: { index, value in
            if (index == 1 && value == 0) || (index == 0 && value == 0.8) { throw Failure.write }
            levels[index] = value
        }, save: { saved = $0 })
    }
    #expect(levels == [0, 0.4])
    #expect(saved == [1, 0.5])
    #expect(ChannelVolumeBalance.adjusted(to: 0.6, current: levels, saved: saved) == [0, 0.6])
}

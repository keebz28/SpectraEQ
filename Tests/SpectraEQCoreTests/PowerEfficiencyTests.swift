import Testing
import SpectraEQCore
@testable import SpectraEQ

@Suite struct PowerEfficiencyTests {
    @Test func powerChangesPreserveAnalyzerSettings() {
        let engine = EQEngine()
        var configuration = SpectrumProcessor.Configuration()
        configuration.fftSize = 8192
        configuration.resolution = .octaveTwentyFourth
        configuration.tiltDBPerOctave = 1.5
        configuration.floorDB = -72
        configuration.ceilingDB = 12
        let model = SpectrumViewModel(
            preFeed: engine.preFeed, postFeed: engine.postFeed,
            configuration: configuration, sampleRate: 48_000
        )
        model.update(configuration: configuration, powerEfficient: true)
        var reduced = configuration
        reduced.fftSize = 2048
        reduced.resolution = .octaveSixth
        #expect(model.pre.configuration == reduced)
        #expect(model.post.configuration == reduced)
        model.update(configuration: configuration, powerEfficient: false)
        #expect(model.pre.configuration == configuration)
        #expect(model.post.configuration == configuration)

        configuration.fftSize = 512
        configuration.resolution = .octaveThird
        model.update(configuration: configuration, powerEfficient: true)
        #expect(model.post.configuration == configuration)
    }
}

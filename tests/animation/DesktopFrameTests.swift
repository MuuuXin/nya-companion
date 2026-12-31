import Testing
@testable import NyaCompanion

struct DesktopFrameTests {
    @Test func desktopSamplingMatchesTypingAndPreservesSources() throws {
        let resources = TestResources.builtIn
        let loaded = try resources.load()
        let typing = loaded.art[.running].frames[0]
        #expect(DesktopFrames.sample(typing, at: DesktopFrames.petSize) === typing)
        let running = try #require(loaded.art.animations["running-left"])
        for source in running.frames + loaded.poses.work {
            let image = DesktopFrames.sample(source, at: DesktopFrames.petSize)
            #expect(image.width == typing.width && image.height == typing.height)
            #expect(source.width == 384 && source.height == 416)
        }
        for source in try resources.loadHelpers() {
            let image = DesktopFrames.sample(source, at: DesktopFrames.helperSize)
            #expect(image.width == 105 && image.height == 113)
            #expect(source.width == 192 && source.height == 208)
        }
    }
}

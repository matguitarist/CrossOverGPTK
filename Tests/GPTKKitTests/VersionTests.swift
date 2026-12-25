import Foundation
import Testing
@testable import GPTKKit

@Suite struct VersionTests {
    @Test func ordersBetasBeforeTheirRelease() throws {
        let sorted = try ["3.0", "4.0b2", "4.0b3", "4.0b10", "4.0", "4.0.1b1", "4.0.1", "4.1"].map { try #require(GPTKVersion($0)) }
        #expect(sorted.shuffled().sorted() == sorted)
    }

    @Test func readsAndTitles() {
        #expect(GPTKVersion("4.0b3")?.title == "4.0 beta 3")
        #expect(GPTKVersion("3.0")?.title == "3.0")
        #expect(GPTKVersion("3") == GPTKVersion("3.0"))
        #expect(GPTKVersion("4.0") != GPTKVersion("4.0b1"))
        for bad in ["", "?", "b3", "4.0b", "4..0", "Originals", ".DS_Store", "4.0 copy"] { #expect(GPTKVersion(bad) == nil, "\(bad)") }
    }

    @Test func readsTheSitesWords() {
        #expect(GPTKVersion(title: "4.0 beta 4") == GPTKVersion("4.0b4"))
        #expect(GPTKVersion(title: "4.0 Beta 10") == GPTKVersion("4.0b10"))
        #expect(GPTKVersion(title: "3.0") == GPTKVersion("3.0"))
        #expect(GPTKVersion(title: "Unknown") == nil)
        #expect(GPTKReleases.version(in: Data("<html>4.0 beta 4</html>".utf8)) == nil)
    }

    @Test func recognizesApplesImages() {
        #expect(ImageNames.isGPTK("Evaluation_environment_for_Windows_games_4.0_beta_4.dmg"))
        #expect(ImageNames.isGPTK("Evaluation environment for Windows games 4.0 beta 3.dmg"))
        #expect(ImageNames.isGPTK("Game_Porting_Toolkit_4.0_beta_4.dmg"))
        #expect(!ImageNames.isGPTK("Evaluation_environment_for_Windows_games_4.0_beta_4.dmg.download"))
        #expect(!ImageNames.isGPTK("Porthole.dmg"))
        #expect(ImageNames.isGPTKVolume("Game Porting Toolkit"))
        #expect(!ImageNames.isGPTKVolume("TimeMachine"))
    }
}

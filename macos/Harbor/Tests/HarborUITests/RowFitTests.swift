import Testing
@testable import HarborUI

struct RowFitTests {
    /// The web app's numbers for a 1440-wide window and a 1100-wide row (mac-row-fit.ts).
    @Test func cardsComeFromTheWindowWithPartOfOneMore() {
        let fit = RowFit.fit(available: 1100, min: RowFit.posterMin, windowWidth: 1440)
        #expect(fit.count == 5)
        let expected = (1100 - 5 * 12) / 5.4
        #expect(abs(fit.cell - expected) < 0.05)
    }

    @Test func aSmallWindowStillShowsAtLeastOneCard() {
        let fit = RowFit.fit(available: 120, min: 260, windowWidth: 600)
        #expect(fit.count == 1 && fit.cell > 0)
    }
}

@Suite struct PageFitTests {
    @Test func pagesShrinkWithTheWindowAndStopWhereTheyCanStillBeRead() {
        #expect(PageFit.scale(width: 1200) == 1 && PageFit.scale(width: 1040) == 1)
        #expect(PageFit.scale(width: 832) == 0.8)
        #expect(PageFit.scale(width: 300) == 0.74)
    }
}

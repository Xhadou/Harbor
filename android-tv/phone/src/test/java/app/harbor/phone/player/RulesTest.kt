package app.harbor.phone.player

import app.harbor.phone.player.FilmAudience.Event
import app.harbor.phone.player.FilmAudience.Order
import app.harbor.phone.player.TapSkips.Act
import app.harbor.phone.player.TapSkips.Side
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.phone.pages.player.raise
import app.harbor.tv.Meta
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RulesTest {
    private fun source(key: String, addon: String? = null, group: String? = null) = FilmSource(key, addon = addon, bingeGroup = group)
    private fun film(vararg keys: String) = PlaybackRequest(Meta(id = "tt1", type = "movie", name = "Film"), "tt1", "tt1", source(keys[0]), keys.drop(1).map { source(it) }, auto = true)

    @Test fun doubleTapsAddUp() {
        val t = TapSkips()
        assertEquals(Act.Waits, t.tap(Side.Forward, 0))
        assertEquals(Act.Skips(Side.Forward, 1), t.tap(Side.Forward, 200))
        assertEquals(Act.Skips(Side.Forward, 2), t.tap(Side.Forward, 900))
        assertEquals(Act.Skips(Side.Forward, 3), t.tap(Side.Forward, 1_600))
        // Too late, and the other side: each begins anew.
        assertEquals(Act.Waits, t.tap(Side.Forward, 2_500))
        assertEquals(Act.Waits, t.tap(Side.Back, 2_600))
        assertEquals(Act.Skips(Side.Back, 1), t.tap(Side.Back, 2_700))
    }

    @Test fun theMiddleNeverSkips() {
        val t = TapSkips()
        t.tap(Side.Middle, 0)
        assertEquals(Act.Waits, t.tap(Side.Middle, 100))
        assertEquals(Side.Back, TapSkips.side(300f, 1000f))
        assertEquals(Side.Middle, TapSkips.side(500f, 1000f))
        assertEquals(Side.Forward, TapSkips.side(700f, 1000f))
    }

    @Test fun jumpsAddUpTo10And20And30() {
        val run = SeekRun()
        assertTrue(run.press(10_000, at = 60_000, duration = 600_000, now = 0))
        assertEquals(70_000, run.target)
        // The film hasn't got there yet: it still counts from where the first began.
        assertFalse(run.press(10_000, at = 61_000, duration = 600_000, now = 200))
        assertEquals(80_000, run.target)
        run.press(10_000, at = 61_000, duration = 600_000, now = 400)
        assertEquals(90_000, run.target)
        run.press(10_000, at = 90_500, duration = 600_000, now = 5_000)
        assertEquals(100_500, run.target)
    }

    @Test fun jumpsStopBeforeTheEnds() {
        val run = SeekRun()
        run.press(-10_000, at = 4_000, duration = 600_000, now = 0)
        assertEquals(0, run.target)
        run.press(10_000, at = 595_000, duration = 600_000, now = 9_000)
        assertEquals(599_000, run.target)
    }

    @Test fun holdingGivesTwiceTheSpeedAtLeast() {
        assertEquals(2f, heldSpeed(1f)); assertEquals(2f, heldSpeed(1.5f)); assertEquals(2.5f, heldSpeed(2.5f))
    }

    @Test fun thePlaceIsKeptOnPauseAndEveryHalfMinute() {
        val k = PlaceKeeper(0)
        assertFalse(k.tick(resting = false, now = 10_000))
        assertTrue(k.tick(resting = true, now = 11_000))
        assertFalse(k.tick(resting = true, now = 90_000))
        assertTrue(k.tick(resting = false, now = 90_250))
        assertFalse(k.tick(resting = false, now = 110_000))
        assertTrue(k.tick(resting = false, now = 120_250))
    }

    @Test fun aSourceThatFailsGivesWayFiveTimes() {
        val g = GiveWay()
        var r = film("a", "b", "c", "d", "e", "f", "g")
        for (key in listOf("b", "c", "d", "e", "f")) { r = g.next(r)!!; assertEquals(key, r.source.key) }
        assertNull(g.next(r))
        assertEquals(5, g.times)
    }

    @Test fun oneThatFailedIsNotTriedAgain() {
        val g = GiveWay()
        val r = g.next(film("a", "b"))!!
        assertNull(g.next(r.copy(others = listOf(source("a")))))
        // Another video begins with a clean slate.
        g.begin(r.copy(videoId = "other"))
        assertFalse(g.hasFailed(source("a")))
        assertEquals(0, g.times)
    }

    @Test fun theNextEpisodeKeepsToTheRelease() {
        val now = source("x", "Addon", "group")
        val best = source("best", "Other", "o"); val addon = source("mine", "Addon", "p"); val group = source("same", "Third", "group")
        assertEquals("same", sameRelease(listOf(best, addon, group), now)!!.key)
        assertEquals("mine", sameRelease(listOf(best, addon), now)!!.key)
        assertEquals("best", sameRelease(listOf(best), now)!!.key)
        assertNull(sameRelease(emptyList(), now))
        assertEquals("best", sameRelease(listOf(best, addon), source("x"))!!.key)
    }

    @Test fun aCallPausesAndGoesOnAfterwards() {
        val a = FilmAudience()
        assertEquals(listOf(Order.Pause, Order.Save), a.hear(Event.CallBegan, playing = true))
        assertEquals(listOf(Order.Play), a.hear(Event.CallEnded, playing = false))
        // A film that stood still stays so.
        a.hear(Event.CallBegan, playing = false)
        assertEquals(emptyList<Order>(), a.hear(Event.CallEnded, playing = false))
    }

    @Test fun pausedDuringACallItStaysPaused() {
        val a = FilmAudience()
        a.hear(Event.CallBegan, true)
        a.hear(Event.Pause, false)
        assertEquals(emptyList<Order>(), a.hear(Event.CallEnded, false))
    }

    @Test fun pulledHeadphonesPauseForGood() {
        val a = FilmAudience()
        assertEquals(listOf(Order.Pause, Order.Save), a.hear(Event.HeadphonesOut, true))
        assertEquals(emptyList<Order>(), a.hear(Event.CallEnded, false))
        assertEquals(emptyList<Order>(), a.hear(Event.Back, false))
    }

    @Test fun outOfSightItRestsAndGoesOnWhenSeen() {
        val a = FilmAudience()
        assertEquals(listOf(Order.Pause, Order.Save), a.hear(Event.Gone, true))
        assertEquals(listOf(Order.Play), a.hear(Event.Back, false))
        assertEquals(listOf(Order.Save), a.hear(Event.Gone, false))
        assertEquals(emptyList<Order>(), a.hear(Event.Back, false))
    }

    @Test fun theLockScreenPlaysTheSoundAlone() {
        val a = FilmAudience()
        a.hear(Event.Gone, true)
        assertEquals(listOf(Order.Play), a.hear(Event.Play, false))
        assertTrue(a.soundAlone)
        // Seen again it simply runs on.
        assertEquals(emptyList<Order>(), a.hear(Event.Back, true))
        assertFalse(a.soundAlone)
    }

    @Test fun choosingAFileRestsTheFilmAndItGoesOn() {
        val a = FilmAudience()
        assertEquals(listOf(Order.Pause, Order.Save), a.hear(Event.Aside, true))
        assertEquals(listOf(Order.Save), a.hear(Event.Gone, false))
        assertEquals(emptyList<Order>(), a.hear(Event.Back, false))
        assertEquals(listOf(Order.Play), a.hear(Event.Returned, false))
        // Android may bring the answer before the page is seen again.
        a.hear(Event.Aside, true); a.hear(Event.Gone, false)
        assertEquals(emptyList<Order>(), a.hear(Event.Returned, false))
        assertEquals(listOf(Order.Play), a.hear(Event.Back, false))
    }

    @Test fun afterChoosingAFileItGoesOnOnlyWhereItRan() {
        val a = FilmAudience()
        a.hear(Event.Aside, false)
        assertEquals(emptyList<Order>(), a.hear(Event.Returned, false))
        a.hear(Event.Aside, true); a.hear(Event.HeadphonesOut, false)
        assertEquals(emptyList<Order>(), a.hear(Event.Returned, false))
        // A call that came meanwhile ends first.
        a.hear(Event.Aside, true); a.hear(Event.CallBegan, false)
        assertEquals(emptyList<Order>(), a.hear(Event.Returned, false))
        assertEquals(listOf(Order.Play), a.hear(Event.CallEnded, false))
    }

    @Test fun aFormatThePhoneCantPlayHasItsOwnWords() {
        val e = SourceError.of(null, exhausted = false, unplayable = true)
        assertEquals("Can't play on this phone", e.title)
        assertFalse(e.retries)
        // After several sources it isn't about this one any more.
        assertEquals("Harbor couldn't start any source", SourceError.of(null, exhausted = true, unplayable = true).title)
        assertTrue(SourceError.of(null, exhausted = false).retries)
    }

    @Test fun closingTheWindowPausesAndKeepsThePlace() {
        val a = FilmAudience()
        a.hear(Event.WindowOpens, true)
        assertEquals(listOf(Order.Pause, Order.Save), a.hear(Event.WindowClosed, true))
        // Nobody sees it: a child's day doesn't go on.
        assertTrue(a.unseen)
        assertEquals(emptyList<Order>(), a.hear(Event.Back, false))
    }

    /** Android stops the small window when the phone is locked, and before it says that it was closed. */
    @Test fun lockedInTheSmallWindowItRests() {
        val a = FilmAudience()
        a.hear(Event.WindowOpens, true)
        assertEquals(listOf(Order.Pause, Order.Save), a.hear(Event.Gone, true))
        assertEquals(listOf(Order.Play), a.hear(Event.Back, false))
        a.hear(Event.Gone, true); a.hear(Event.WindowClosed, false)
        assertEquals(emptyList<Order>(), a.hear(Event.Back, false))
    }

    @Test fun aCallThatEndsUnseenWaitsForTheScreen() {
        val a = FilmAudience()
        a.hear(Event.CallBegan, true); a.hear(Event.Gone, false)
        assertEquals(emptyList<Order>(), a.hear(Event.CallEnded, false))
        assertEquals(listOf(Order.Play), a.hear(Event.Back, false))
    }

    @Test fun whatAnEndBrings() {
        assertEquals(FilmEnd.Next, FilmEnd.of(1_200_000, hasNext = true, autoPlay = true))
        assertEquals(FilmEnd.Close, FilmEnd.of(1_200_000, hasNext = true, autoPlay = false))
        assertEquals(FilmEnd.Stay, FilmEnd.of(60_000, hasNext = true, autoPlay = true))
        assertEquals(FilmEnd.Stay, FilmEnd.of(1_200_000, hasNext = true, autoPlay = true, nearEnd = true))
        assertTrue(endedEarly(100, 1_000)); assertFalse(endedEarly(900, 1_000)); assertFalse(endedEarly(5, 0))
    }

    @Test fun moreLikeThisComesOnceAtTheEnd() {
        val e = EndScreenRule()
        assertEquals(EndScreenRule.Step.None, e.look(500_000, 600_000, false, 4))
        assertEquals(EndScreenRule.Step.None, e.look(600_000, 600_000, true, null))
        assertEquals(EndScreenRule.Step.Show, e.look(600_000, 600_000, true, 4))
        assertEquals(EndScreenRule.Step.None, e.look(600_000, 600_000, true, 4))
        assertEquals(EndScreenRule.Step.Away, e.look(5_000, 600_000, false, 4))
        assertEquals(EndScreenRule.Step.Close, EndScreenRule().look(600_000, 600_000, true, 0))
    }

    @Test fun stillWatchingAsksAfterThree() {
        val u = Unattended(3)
        assertFalse(u.asks()); assertFalse(u.asks()); assertTrue(u.asks())
        u.touched()
        assertFalse(u.asks())
        assertFalse(Unattended(0).run { repeat(9) { asks() }; asks() })
    }

    @Test fun aClipInPlaceOfTheFilm() {
        assertTrue(PlaceholderClip.standsIn(20_000, 120, false))
        assertFalse(PlaceholderClip.standsIn(60_000, 1, false))
        assertFalse(PlaceholderClip.standsIn(100_000, null, true))
        assertFalse(PlaceholderClip.standsIn(7_200_000, 120, false))
    }

    @Test fun readAheadFitsThePhone() {
        assertEquals(24 shl 20, readAheadBytes(64)); assertEquals(64 shl 20, readAheadBytes(256)); assertEquals(128 shl 20, readAheadBytes(1024))
    }

    @Test fun subtitlesStandClearOfTheControls() {
        val look = SubtitleLook()
        val own = look.raise(0f)
        assertTrue(look.raise(0.3f) > 0.3f); assertEquals(0.9f, look.raise(1f), 0f)
        // Set higher than the controls reach, they stay where they are.
        assertEquals(own, look.raise(own / 4), 0f)
    }

    @Test fun words() {
        assertEquals("1:02:03", clockText(3_723_000)); assertEquals("0:09", clockText(9_900))
        assertEquals("1.25×", speedText(1.25f)); assertEquals("2×", speedText(2f)); assertEquals("0.5×", speedText(0.5f))
        assertEquals("0 s", delayText(0)); assertEquals("+0.3 s", delayText(300)); assertEquals("−1.0 s", delayText(-1_000))
    }
}

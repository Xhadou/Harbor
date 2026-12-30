package app.harbor.phone.player

/**
 * Who sees and hears the film: the screen, Android's small window, or nobody. What happens to the
 * app, the window, a call and the headphones comes in as events; what the player has to do about it
 * goes out as orders, in their order.
 */
class FilmAudience {
    enum class Event {
        /** The page can't be seen any more, and is there again. */
        Gone, Back,
        WindowOpens, WindowClosed,
        /** Somebody asked: a finger, the lock screen, headphones. */
        Play, Pause,
        CallBegan, CallEnded,
        /** Another app plays for good. */
        SoundLost,
        HeadphonesOut,
        /** Harbor itself opens a page of Android's over the film, to choose a file, and is done with it. */
        Aside, Returned,
    }

    enum class Order { Play, Pause, Save }

    var windowOn = false
        private set
    var unseen = false
        private set
    /** Asked for from the lock screen or a headset while nothing shows the film. */
    var soundAlone = false
        private set
    /** It ran as it went out of sight: it goes on when somebody sees it again. */
    private var goesOn = false
    /** It ran as Harbor put that page over it. */
    private var aside = false
    private var inCall = false
    private var heldByCall = false

    fun hear(e: Event, playing: Boolean): List<Order> = when (e) {
        Event.Gone -> {
            unseen = true
            if (soundAlone) listOf(Order.Save)
            else {
                if (playing) goesOn = true
                rest(playing)
            }
        }
        Event.Back -> {
            unseen = false; soundAlone = false
            if (goesOn && !inCall) { goesOn = false; listOf(Order.Play) }
            else { if (goesOn) heldByCall = true; goesOn = false; emptyList() }
        }
        Event.WindowOpens -> { windowOn = true; emptyList() }
        Event.WindowClosed -> { windowOn = false; unseen = true; soundAlone = false; goesOn = false; heldByCall = false; aside = false; rest(playing) }

        Event.Play -> {
            // Whoever plays has done with the call.
            inCall = false; heldByCall = false; goesOn = false; aside = false
            if (unseen) soundAlone = true
            listOf(Order.Play)
        }
        Event.Pause -> { heldByCall = false; goesOn = false; aside = false; if (playing) listOf(Order.Pause, Order.Save) else emptyList() }

        Event.CallBegan -> {
            inCall = true
            heldByCall = heldByCall || playing
            if (playing) listOf(Order.Pause, Order.Save) else emptyList()
        }
        Event.CallEnded -> {
            inCall = false
            val goes = heldByCall
            heldByCall = false
            if (!goes) emptyList()
            else if (unseen && !soundAlone) { goesOn = true; emptyList() }
            else listOf(Order.Play)
        }
        Event.SoundLost, Event.HeadphonesOut -> {
            goesOn = false; heldByCall = false; aside = false
            if (playing) listOf(Order.Pause, Order.Save) else emptyList()
        }
        Event.Aside -> { aside = playing; if (playing) listOf(Order.Pause, Order.Save) else emptyList() }
        Event.Returned -> {
            val goes = aside
            aside = false
            when {
                !goes -> emptyList()
                inCall -> { heldByCall = true; emptyList() }
                unseen -> { goesOn = true; emptyList() }
                else -> listOf(Order.Play)
            }
        }
    }

    private fun rest(playing: Boolean) = if (playing) listOf(Order.Pause, Order.Save) else listOf(Order.Save)
}

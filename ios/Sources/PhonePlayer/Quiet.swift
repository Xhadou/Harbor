import HarborKit

/// The simulator plays through the Mac's own speakers, over whatever is heard there: nothing in it makes a sound
/// unless `HARBOR_DEV_SOUND=1` asks for it. mpv's null output keeps real time. A phone is never quiet.
public enum Quiet {
    #if targetEnvironment(simulator)
    public static let on = HarborEnvironment.current["HARBOR_DEV_SOUND"] != "1"
    #else
    public static let on = false
    #endif
}

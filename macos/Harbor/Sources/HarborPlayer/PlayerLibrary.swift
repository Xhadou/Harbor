import CMpv

public enum PlayerLibrary {
    /// The mpv the app loaded, as it names itself; nil when it can't start.
    public static var version: String? {
        guard let h = mpv_create() else { return nil }
        defer { mpv_terminate_destroy(h) }
        guard mpv_initialize(h) >= 0, let text = mpv_get_property_string(h, "mpv-version") else { return nil }
        defer { mpv_free(text) }
        return String(cString: text)
    }
}

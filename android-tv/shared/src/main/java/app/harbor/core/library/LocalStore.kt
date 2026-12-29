package app.harbor.core.library

/** What stays on the phone: collections, reminders, searches. */
interface LocalStore {
    fun string(key: String): String?
    fun set(value: String, key: String)
    fun remove(key: String)
}

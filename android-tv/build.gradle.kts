plugins {
    id("com.android.application") version "9.3.1" apply false
    id("com.android.library") version "9.3.1" apply false
    // Applied nowhere: Android's plugin compiles Kotlin itself, with the version named here.
    id("org.jetbrains.kotlin.android") version "2.4.21" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.4.21" apply false
    id("org.jetbrains.kotlin.plugin.serialization") version "2.4.21" apply false
}

// Tests never reach a live service: whatever isn't on this computer goes to a proxy nobody listens at, and fails at once.
subprojects {
    tasks.withType<Test>().configureEach {
        for (scheme in listOf("http", "https")) {
            systemProperty("$scheme.proxyHost", "127.0.0.1")
            systemProperty("$scheme.proxyPort", "9")
        }
        systemProperty("http.nonProxyHosts", "localhost|127.*|[::1]")
    }
}

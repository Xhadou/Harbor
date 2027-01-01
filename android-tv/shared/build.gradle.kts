plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

android {
    namespace = "app.harbor.shared"
    compileSdk = 35
    defaultConfig {
        minSdk = 28
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        consumerProguardFiles("consumer-rules.pro")
        // MyAnimeList's terms ask that this app's client id not be disclosed, so it comes from
        // ~/.gradle/gradle.properties and is never kept in the source. Without it MyAnimeList
        // is not used in that build.
        val malClientId = providers.gradleProperty("HARBOR_MAL_CLIENT_ID").getOrElse("").trim()
        buildConfigField("String", "MAL_CLIENT_ID", "\"$malClientId\"")
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // NewPipeExtractor uses java.nio.file, which Android has only from API 26 and fully from 33.
        isCoreLibraryDesugaringEnabled = true
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    // AppModel is an Android view model: what it asks of Android in a test answers with nothing.
    testOptions { unitTests.isReturnDefaultValues = true }
    sourceSets {
        // The rules about sources and subtitles lean on regular expressions, which Android reads with another engine than this
        // computer: the same tests run here and on a device, with the Mac's expected answers packed into the test app.
        getByName("test").kotlin.srcDir("src/bothTest/java")
        getByName("androidTest") {
            kotlin.srcDir("src/bothTest/java")
            assets.srcDir("../../macos/Harbor/Tests/HarborKitTests/Fixtures")
        }
    }
}

dependencies {
    // Only for state that a screen can watch: nothing is drawn here.
    api(platform("androidx.compose:compose-bom:2024.12.01"))
    api("androidx.compose.runtime:runtime")
    api("androidx.compose.ui:ui")
    api("androidx.lifecycle:lifecycle-viewmodel:2.8.7")
    api("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-datasource-okhttp:1.5.1")
    implementation("androidx.media3:media3-ui:1.5.1")
    // FFmpeg's sound decoders (Dolby, DTS), which many devices have none of. Jellyfin's build, GPL-3.0.
    implementation("org.jellyfin.media3:media3-ffmpeg-decoder:1.5.0+1")
    implementation("androidx.core:core-ktx:1.15.0")
    // Turns a trailer's YouTube id into a stream ExoPlayer can play (the Mac uses yt-dlp).
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.27.1")
    api("com.squareup.okhttp3:okhttp:4.12.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    api("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.4")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
}

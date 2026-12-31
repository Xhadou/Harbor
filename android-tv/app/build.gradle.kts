plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

android {
    namespace = "app.harbor.tv"
    compileSdk = 35

    defaultConfig {
        applicationId = "app.harbor.tv"
        minSdk = 28
        targetSdk = 34
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        versionCode = 34
        versionName = "0.14.2"
    }

    // In-app updates only install over an APK signed with the same key, so every
    // published release must use this one. The keystore and its password live
    // outside the repo, in ~/.gradle/gradle.properties.
    val releaseKeystore = providers.gradleProperty("HARBOR_TV_KEYSTORE").orNull
    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = providers.gradleProperty("HARBOR_TV_KEYSTORE_PASSWORD").get()
                keyAlias = providers.gradleProperty("HARBOR_TV_KEY_ALIAS").get()
                keyPassword = storePassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.findByName("release")
        }
    }
    // Only when this app's release is what's being built: the other modules need no key.
    if (releaseKeystore == null) gradle.taskGraph.whenReady {
        if (hasTask(":app:packageRelease") || hasTask(":app:signReleaseBundle"))
            throw GradleException("Release signing key missing: set HARBOR_TV_KEYSTORE in ~/.gradle/gradle.properties")
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // NewPipeExtractor uses java.nio.file, which Android has only from API 26 and fully from 33.
        isCoreLibraryDesugaringEnabled = true
    }
    buildFeatures {
        compose = true
    }
    // As in the shared module: what a test's model asks of Android is answered with nothing.
    testOptions { unitTests.isReturnDefaultValues = true }
    // The decoder is native code for four kinds of processor; compressed, the APK stays small to
    // download, and the TV unpacks only its own.
    packaging { jniLibs { useLegacyPackaging = true } }
}

dependencies {
    implementation(project(":shared"))
    implementation(project(":loaf"))
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.animation:animation")
    // Only the rail's few icons survive R8 in a release build.
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.tv:tv-material:1.0.0")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.5.1")
    implementation("androidx.media3:media3-ui:1.5.1")
    // FFmpeg's sound decoders (Dolby, DTS), which many TVs have none of. Jellyfin's build, GPL-3.0.
    implementation("org.jellyfin.media3:media3-ffmpeg-decoder:1.5.0+1")
    implementation("androidx.tvprovider:tvprovider:1.0.0")
    implementation("androidx.media3:media3-datasource-okhttp:1.5.1")
    implementation("io.coil-kt:coil-compose:2.7.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    // Turns a trailer's YouTube id into a stream ExoPlayer can play (the Mac uses yt-dlp).
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.27.1")
    // Draws the QR code a phone scans to answer what the TV asks (PhoneInput.kt).
    implementation("com.google.zxing:core:3.5.4")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.4")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}

androidComponents.onVariants { variant ->
    val name = variant.name.replaceFirstChar { it.uppercase() }
    val notices = tasks.register<LicenceNotices>("licenceNotices$name") {
        libraries.addAll(variant.runtimeConfiguration.incoming.resolutionResult.rootComponent.map(::modulesUnder))
        // The desugared Java library is compiled into the APK without being on the runtime classpath.
        libraries.addAll(configurations.getByName("coreLibraryDesugaring").incoming.resolutionResult.rootComponent.map { root ->
            modulesUnder(root).filter { it.startsWith("com.android.tools:desugar_jdk_libs_nio:") }.toSet()
        })
        version.set(android.defaultConfig.versionName)
        appName.set("Loaf TV")
        about.set(
            """
            |Loaf TV {v}
            |
            |This app includes NewPipeExtractor and Jellyfin's build of FFmpeg's sound decoders, which are under the GNU General Public License, so Loaf TV is distributed under the GNU GPL, version 3. Loaf's own code is under the MIT License.
            |
            |FFmpeg (ffmpeg.org) is under the GNU Lesser General Public License, version 2.1 or later.
            |
            |It comes with no warranty, to the extent the law allows. You may copy, change and share it under the terms of the GPL.
            |
            |The source code for this version is at:
            |github.com/Xhadou/Harbor/releases/tag/tv-v{v}
            |
            |This product uses the TMDB API but is not endorsed or certified by TMDB.
            |
            |Metadata provided by TheTVDB. Please consider adding missing information or subscribing: thetvdb.com
            |""".trimMargin(),
        )
        alsoIn.set("SIL Open Font License 1.1\nInter, the typeface")
        pages.set(
            listOf(
                "GNU GPL 3.0|GPL-3.0-or-later.txt",
                "GNU LGPL 2.1|LGPL-2.1.txt",
                "GNU GPL 2.0, Classpath Exception|GPL-2.0-classpath-exception.txt",
                "Apache License 2.0|Apache-2.0.txt",
                "Mozilla Public License 2.0|MPL-2.0.txt",
                "Loaf, built on Harbor (MIT)|Harbor.txt",
                "jsoup (MIT)|MIT-jsoup.txt",
                "Protocol Buffers (BSD)|BSD-3-protobuf.txt",
                "Inter typeface (OFL)|LICENSE-OFL-Inter.txt",
            ),
        )
        texts.from(
            rootProject.fileTree("third-party"),
            listOf("GPL-3.0-or-later.txt", "Apache-2.0.txt", "Harbor.txt").map { rootProject.file("../src/assets/licenses/$it") },
        )
    }
    variant.sources.assets?.addGeneratedSourceDirectory(notices, LicenceNotices::outputDirectory)
}

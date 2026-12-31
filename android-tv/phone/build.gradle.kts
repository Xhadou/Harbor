plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

android {
    namespace = "app.harbor.phone"
    compileSdk { version = release(37) { minorApiLevel = 1 } }

    defaultConfig {
        applicationId = "app.harbor.phone"
        minSdk = 28
        targetSdk = 37
        versionCode = 6
        versionName = "1.3.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    // As the TV's: in-app updates only install over an APK signed with the same key, which lives outside
    // the repo, in ~/.gradle/gradle.properties.
    val releaseKeystore = providers.gradleProperty("HARBOR_ANDROID_KEYSTORE").orNull
    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = providers.gradleProperty("HARBOR_ANDROID_KEYSTORE_PASSWORD").get()
                keyAlias = providers.gradleProperty("HARBOR_ANDROID_KEY_ALIAS").get()
                keyPassword = storePassword
            }
        }
    }
    // Only when this app's release is what's being built: the other modules need no key.
    if (releaseKeystore == null) gradle.taskGraph.whenReady {
        if (hasTask(":phone:packageRelease") || hasTask(":phone:signReleaseBundle"))
            throw GradleException("Release signing key missing: set HARBOR_ANDROID_KEYSTORE in ~/.gradle/gradle.properties")
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
            // What phones have; the other two are for emulators on older computers.
            ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    packaging { jniLibs { useLegacyPackaging = true } }
    // As in :shared: the model is made in tests, on an Android that does nothing.
    testOptions { unitTests.isReturnDefaultValues = true }
    // The Mac's little films, for the pictures over the timeline.
    sourceSets.getByName("androidTest").assets.srcDir("../../macos/Harbor/Tests/HarborKitTests/Fixtures/Films")
}

dependencies {
    implementation(project(":shared"))
    implementation(project(":loaf"))
    implementation(project(":words"))
    val composeBom = platform("androidx.compose:compose-bom:2026.12.00")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.animation:animation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation("androidx.core:core-ktx:1.20.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.11.1")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.1")
    implementation("androidx.lifecycle:lifecycle-service:2.11.1")
    implementation("androidx.biometric:biometric:1.4.0")
    implementation("androidx.work:work-runtime-ktx:2.12.0")
    implementation("dev.chrisbanes.haze:haze:2.3.0")
    implementation("dev.chrisbanes.haze:haze-blur:2.3.0")
    implementation("dev.chrisbanes.haze:haze-glass:2.3.0")
    // The newest Media3 that both the subtitle drawer and the sound decoder are built for.
    implementation("androidx.media3:media3-exoplayer:1.8.0")
    implementation("androidx.media3:media3-exoplayer-hls:1.8.0")
    implementation("androidx.media3:media3-session:1.8.0")
    implementation("androidx.media3:media3-ui:1.8.0")
    implementation("androidx.media3:media3-datasource-okhttp:1.8.0")
    // Dolby and DTS sound where the phone has no decoder. Jellyfin's build, GPL-3.0.
    implementation("org.jellyfin.media3:media3-ffmpeg-decoder:1.8.0+1")
    // Styled subtitles, drawn by libass.
    implementation("io.github.peerless2012:ass-media:0.5.1")
    implementation("io.github.peerless2012:ass-kt:0.5.1")
    // The code on a TV: the camera's picture, and the reader, which needs nothing of Google's on the phone.
    implementation("androidx.camera:camera-camera2:1.7.0")
    implementation("androidx.camera:camera-lifecycle:1.7.0")
    implementation("androidx.camera:camera-compose:1.7.0")
    implementation("com.google.zxing:core:3.5.4")
    implementation("io.coil-kt:coil-compose:2.7.0")
    implementation("io.coil-kt:coil-svg:2.7.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.4")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
}

// The terms of what goes into the APK, written into it (buildSrc).
androidComponents.onVariants { variant ->
    val name = variant.name.replaceFirstChar { it.uppercase() }
    val notices = tasks.register<LicenceNotices>("licenceNotices$name") {
        libraries.addAll(variant.runtimeConfiguration.incoming.resolutionResult.rootComponent.map(::modulesUnder))
        // The desugared Java library is compiled into the APK without being on the runtime classpath.
        libraries.addAll(configurations.getByName("coreLibraryDesugaring").incoming.resolutionResult.rootComponent.map { root ->
            modulesUnder(root).filter { it.startsWith("com.android.tools:desugar_jdk_libs_nio:") }.toSet()
        })
        version.set(android.defaultConfig.versionName)
        appName.set("Loaf")
        appName.set("Loaf")
        about.set(
            """
            |Loaf {v}
            |
            |This app includes NewPipeExtractor and Jellyfin's build of FFmpeg's sound decoders, which are under the GNU General Public License, so Loaf for Android phones is distributed under the GNU GPL, version 3. Loaf's own code is under the MIT License.
            |
            |FFmpeg (ffmpeg.org) is under the GNU Lesser General Public License, version 2.1 or later. Styled subtitles are drawn by libass, with FriBidi under the GNU LGPL, version 2.1 or later, and others listed with the libraries.
            |
            |Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved.
            |
            |It comes with no warranty, to the extent the law allows. You may copy, change and share it under the terms of the GPL.
            |
            |The source code for this version is at:
            |github.com/Xhadou/Harbor/releases/tag/android-v{v}
            |
            |This product uses the TMDB API but is not endorsed or certified by TMDB.
            |
            |Metadata provided by TheTVDB. Please consider adding missing information or subscribing: thetvdb.com
            |""".trimMargin(),
        )
        alsoIn.set(
            """
            |Compiled into ass-media's library, which draws subtitles
            |libass - ISC License
            |FreeType - FreeType License
            |HarfBuzz, Expat, fontconfig - MIT licences
            |FriBidi - GNU LGPL, version 2.1 or later
            |libunibreak - zlib License
            |libc++ (LLVM) - Apache License 2.0 with LLVM Exceptions
            |
            |Compiled into CameraX's library, which turns the camera's pictures
            |libyuv - BSD 3-Clause License
            |
            |SIL Open Font License 1.1
            |Inter, the typeface
            """.trimMargin(),
        )
        pages.set(
            listOf(
                "GNU GPL 3.0|GPL-3.0-or-later.txt",
                "GNU LGPL 2.1|LGPL-2.1.txt",
                "GNU GPL 2.0, Classpath Exception|GPL-2.0-classpath-exception.txt",
                "Apache License 2.0|Apache-2.0.txt",
                "Mozilla Public License 2.0|MPL-2.0.txt",
                "Loaf, built on Harbor (MIT)|Harbor.txt",
                "jsoup (MIT)|MIT-jsoup.txt",
                "Checker Framework (MIT)|MIT-checker-framework.txt",
                "Protocol Buffers (BSD)|BSD-3-protobuf.txt",
                "libyuv (BSD)|BSD-3-libyuv.txt",
                "Inter typeface (OFL)|LICENSE-OFL-Inter.txt",
                "libass (ISC)|ISC-libass.txt",
                "libass-android (MIT)|MIT-libass-android.txt",
                "FreeType|FTL-freetype.txt",
                "HarfBuzz (MIT)|MIT-harfbuzz.txt",
                "Expat (MIT)|MIT-expat.txt",
                "fontconfig|MIT-fontconfig.txt",
                "libunibreak (zlib)|Zlib-libunibreak.txt",
            ),
        )
        texts.from(
            rootProject.fileTree("third-party"),
            listOf("GPL-3.0-or-later.txt", "Apache-2.0.txt", "Harbor.txt").map { rootProject.file("../src/assets/licenses/$it") },
        )
    }
    variant.sources.assets?.addGeneratedSourceDirectory(notices, LicenceNotices::outputDirectory)
}

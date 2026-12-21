import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.api.artifacts.result.ResolvedComponentResult
import org.gradle.api.artifacts.result.ResolvedDependencyResult

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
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
        versionCode = 25
        versionName = "0.10.8"
        // MyAnimeList's terms ask that this app's client id not be disclosed, so it comes from
        // ~/.gradle/gradle.properties and is never kept in the source. Without it MyAnimeList
        // is not used in that build.
        val malClientId = providers.gradleProperty("HARBOR_MAL_CLIENT_ID").getOrElse("").trim()
        buildConfigField("String", "MAL_CLIENT_ID", "\"$malClientId\"")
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
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
                ?: throw GradleException("Release signing key missing: set HARBOR_TV_KEYSTORE in ~/.gradle/gradle.properties")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // NewPipeExtractor uses java.nio.file, which Android has only from API 26 and fully from 33.
        isCoreLibraryDesugaringEnabled = true
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    // The decoder is native code for four kinds of processor; compressed, the APK stays small to
    // download, and the TV unpacks only its own.
    packaging { jniLibs { useLegacyPackaging = true } }
}

dependencies {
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

/**
 * The APK carries GPL code, so it must carry the terms. They are written at build time from the
 * libraries that go into it, so the list cannot fall behind; a library with no licence recorded
 * here stops the build. Settings > Licences shows the files this writes.
 */
abstract class LicenceNotices : DefaultTask() {
    @get:Input abstract val libraries: SetProperty<String>
    @get:Input abstract val version: Property<String>
    @get:InputFiles abstract val texts: ConfigurableFileCollection
    @get:OutputDirectory abstract val outputDirectory: DirectoryProperty

    private val apache = "Apache License 2.0"

    private fun licenceOf(id: String): String = when {
        id.startsWith("com.github.teamnewpipe:NewPipeExtractor:", ignoreCase = true) -> "GNU GPL, version 3 or later"
        id.startsWith("com.github.teamnewpipe:nanojson:", ignoreCase = true) -> apache
        id.startsWith("org.jellyfin.media3:") -> "GNU GPL, version 3"
        id.startsWith("com.android.tools:desugar_jdk_libs") -> "GNU GPL, version 2, with the Classpath Exception"
        id.startsWith("org.mozilla:") -> "Mozilla Public License 2.0"
        id.startsWith("org.jsoup:") -> "MIT License"
        id.startsWith("com.google.protobuf:") -> "BSD 3-Clause License"
        listOf("androidx.", "org.jetbrains", "com.squareup.", "io.coil-kt:", "com.google.accompanist:", "com.google.guava:", "com.google.code.findbugs:", "com.google.zxing:")
            .any { id.startsWith(it) } -> apache
        else -> throw GradleException("No licence recorded for $id: add it to LicenceNotices in app/build.gradle.kts")
    }

    @TaskAction
    fun write() {
        val dir = outputDirectory.get().asFile.resolve("licences")
        dir.deleteRecursively()
        dir.mkdirs()
        val byName = texts.files.associateBy { it.name }
        // The texts are hard-wrapped for a terminal; a line that runs on is rejoined so the TV wraps it once.
        val runsOn = Regex("(?<=[^\\n]{55,200}\\S)[ \\t]*\\n(?=[A-Za-z(\"'])")
        fun text(name: String) = byName.getValue(name).readText().replace("\r\n", "\n").replace(runsOn, " ")
        val v = version.get()
        val list = libraries.get().filterNot { it.substringBeforeLast(':').endsWith("-bom") }.sorted()
        val documents = listOf(
            "About Harbor TV" to """
                |Harbor TV $v
                |
                |This app includes NewPipeExtractor and Jellyfin's build of FFmpeg's sound decoders, which are under the GNU General Public License, so Harbor TV is distributed under the GNU GPL, version 3. Harbor's own code is under the MIT License.
                |
                |FFmpeg (ffmpeg.org) is under the GNU Lesser General Public License, version 2.1 or later.
                |
                |It comes with no warranty, to the extent the law allows. You may copy, change and share it under the terms of the GPL.
                |
                |The source code for this version is at:
                |github.com/Xhadou/Harbor/releases/tag/tv-v$v
                |
                |This product uses the TMDB API but is not endorsed or certified by TMDB.
                |
                |Metadata provided by TheTVDB. Please consider adding missing information or subscribing: thetvdb.com
                |""".trimMargin(),
            "Libraries in this app" to list.groupBy(::licenceOf).toSortedMap().entries.joinToString("\n\n") { (licence, ids) ->
                licence + "\n" + ids.joinToString("\n")
            } + "\n\nSIL Open Font License 1.1\nInter, the typeface",
            "GNU GPL 3.0" to text("GPL-3.0-or-later.txt"),
            "GNU LGPL 2.1" to text("LGPL-2.1.txt"),
            "GNU GPL 2.0, Classpath Exception" to text("GPL-2.0-classpath-exception.txt"),
            "Apache License 2.0" to text("Apache-2.0.txt"),
            "Mozilla Public License 2.0" to text("MPL-2.0.txt"),
            "Harbor (MIT)" to text("Harbor.txt"),
            "jsoup (MIT)" to text("MIT-jsoup.txt"),
            "Protocol Buffers (BSD)" to text("BSD-3-protobuf.txt"),
            "Inter typeface (OFL)" to text("LICENSE-OFL-Inter.txt"),
        )
        documents.forEachIndexed { i, (title, body) -> dir.resolve("%02d %s.txt".format(i, title)).writeText(body) }
    }
}

/** Every library in the resolved graph under [root], as group:name:version. */
fun modulesUnder(root: ResolvedComponentResult): Set<String> {
    val seen = mutableSetOf<ResolvedComponentResult>()
    val queue = mutableListOf(root)
    val found = mutableSetOf<String>()
    while (queue.isNotEmpty()) {
        val next = queue.removeLast()
        if (!seen.add(next)) continue
        (next.id as? ModuleComponentIdentifier)?.let { found.add("${it.group}:${it.module}:${it.version}") }
        next.dependencies.filterIsInstance<ResolvedDependencyResult>().forEach { queue.add(it.selected) }
    }
    return found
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
        texts.from(
            rootProject.fileTree("third-party"),
            listOf("GPL-3.0-or-later.txt", "Apache-2.0.txt", "Harbor.txt").map { rootProject.file("../src/assets/licenses/$it") },
        )
    }
    variant.sources.assets?.addGeneratedSourceDirectory(notices, LicenceNotices::outputDirectory)
}

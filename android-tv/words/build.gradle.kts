// The words and lists the Mac and iPhone apps bring along, copied from where they already are.
// An app that depends on this module has them in its assets ("Strings", "Lists"); they are kept
// out of :shared so that the TV app, which has its own, does not carry them.
plugins {
    id("com.android.library")
}

android {
    namespace = "app.harbor.words"
    compileSdk = 35
    defaultConfig { minSdk = 28 }
}

abstract class CopyBundled : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val strings: ConfigurableFileCollection

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val lists: ConfigurableFileCollection

    /** The streaming services' marks, by the name `StreamingServices` gives them. */
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val serviceMarks: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val assets: DirectoryProperty

    @get:Inject
    abstract val files: FileSystemOperations

    @TaskAction
    fun copy() {
        files.sync {
            into(assets)
            duplicatesStrategy = DuplicatesStrategy.FAIL
            into("Strings") { from(strings) }
            into("Lists") { from(lists) }
            into("Lists/services") { from(serviceMarks) }
        }
    }
}

val repo: File = rootDir.parentFile
val copyBundled = tasks.register<CopyBundled>("copyBundled") {
    // Two letters: own.json, the script's own input, stays behind.
    strings.from(fileTree(repo.resolve("macos/Harbor/Strings")) { include("??.json") })
    lists.from(
        fileTree(repo.resolve("src/data/curated")) { include("*.json") },
        fileTree(repo.resolve("src/data/film-registry")) { include("*.json") },
        listOf(
            "macos/Harbor/Lists/lists.json",
            "src/data/awards.json",
            "src/data/criterion-spine.json",
            "src/data/crunchyroll-awards.json",
            "src/data/taaf-awards.json",
            "src/data/japan-media-arts-awards.json",
            "src/data/r-anime-awards.json",
            "src/data/animation-kobe-awards.json",
            "src/data/anime-award-ids.json",
            "src/lib/providers/tmdb/brand-index.json",
            "src/lib/providers/tmdb/brand-index-top.json",
        ).map { repo.resolve(it) },
    )
    serviceMarks.from(fileTree(repo.resolve("public/services")) { include("*.svg", "hidive.png", "kanopy.png") })
}

androidComponents {
    onVariants { it.sources.assets?.addGeneratedSourceDirectory(copyBundled, CopyBundled::assets) }
}

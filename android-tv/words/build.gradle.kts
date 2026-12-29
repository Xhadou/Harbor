import groovy.json.JsonSlurper

// The words, lists and marks the Mac app brings along, copied from where they already are.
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

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val logos: ConfigurableFileCollection

    /** Looked through for what lists.json names; other apps' pictures there are left. */
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val awards: ConfigurableFileCollection

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val scores: ConfigurableFileCollection

    @get:InputFile
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val laurel: RegularFileProperty

    @get:OutputDirectory
    abstract val assets: DirectoryProperty

    @get:Inject
    abstract val files: FileSystemOperations

    @TaskAction
    fun copy() {
        @Suppress("UNCHECKED_CAST")
        fun listed(json: File) = JsonSlurper().parse(json) as Map<String, List<Map<String, Any?>>>
        val lists = lists.files.first { it.name == "lists.json" }.let(::listed)
        val awardLogos = (lists.getValue("awards") + lists.getValue("animeAwards")).mapNotNull { it["logo"] as String? }
        files.sync {
            into(assets)
            duplicatesStrategy = DuplicatesStrategy.FAIL
            into("Strings") { from(strings) }
            into("Lists") { from(this@CopyBundled.lists) }
            into("Lists/logos") { from(logos) }
            into("Lists/awards") {
                from(awards)
                include(awardLogos)
            }
            into("Lists/scores") { from(scores) }
        }
        // The wreath around an award's mark is drawn in the page there; here it is a picture in one colour.
        val paths = Regex(""" d="[^"]*"""").findAll(laurel.get().asFile.readText()).joinToString("") { "<path${it.value}/>\n" }
        assets.file("Lists/laurel.svg").get().asFile.writeText(
            """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2000 1682"><g transform="translate(0 -159.2)">""" + "\n$paths</g></svg>\n",
        )
        // Every mark lists.json names has to be there, or its tile would be bare.
        val missing = (awardLogos.map { "Lists/awards/$it" } + lists.getValue("lists").mapNotNull { it["logo"] }.map { "Lists/logos/$it" })
            .distinct().filterNot { assets.file(it).get().asFile.isFile }
        check(missing.isEmpty()) { "Not copied: ${missing.joinToString()}" }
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
    logos.from(fileTree(repo.resolve("src/assets/curated")), repo.resolve("src/assets/awards/nyt-logo.svg"))
    awards.from(fileTree(repo.resolve("public/awards")))
    scores.from(
        fileTree(repo.resolve("macos/Harbor/Lists/scores")),
        listOf(
            "src/assets/addon-logos/letterboxd.png",
            "src/assets/addon-logos/mdblist.png",
            "src/assets/addon-logos/tmdb.png",
            "src/assets/service-logos/metacritic.png",
            "src/assets/simkl.png",
            "src/assets/stremio.png",
            "src/assets/trakt.svg",
        ).map { repo.resolve(it) },
    )
    laurel = repo.resolve("src/components/icons/laurel.tsx")
}

androidComponents {
    onVariants { it.sources.assets?.addGeneratedSourceDirectory(copyBundled, CopyBundled::assets) }
}

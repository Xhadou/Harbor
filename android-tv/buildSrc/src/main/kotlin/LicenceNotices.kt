import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.api.artifacts.result.ResolvedComponentResult
import org.gradle.api.artifacts.result.ResolvedDependencyResult
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.provider.ListProperty
import org.gradle.api.provider.Property
import org.gradle.api.provider.SetProperty
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.TaskAction

/**
 * The APKs carry GPL code, so each must carry the terms. They are written at build time from the
 * libraries that go into it, so the list cannot fall behind; a library with no licence recorded
 * here stops the build. Settings > Licences shows the files this writes.
 */
abstract class LicenceNotices : DefaultTask() {
    @get:Input abstract val libraries: SetProperty<String>
    @get:Input abstract val version: Property<String>
    @get:InputFiles abstract val texts: ConfigurableFileCollection
    @get:OutputDirectory abstract val outputDirectory: DirectoryProperty
    /** The app's name, in the title of the first page. */
    @get:Input abstract val appName: Property<String>
    /** The first page; `{v}` stands for the version. */
    @get:Input abstract val about: Property<String>
    /** What follows the list of libraries: what is in the app without being one. */
    @get:Input abstract val alsoIn: Property<String>
    /** The licences' own texts, each as `title|file`, in the order they are listed. */
    @get:Input abstract val pages: ListProperty<String>

    private val apache = "Apache License 2.0"

    private fun licenceOf(id: String): String = when {
        id.startsWith("com.github.teamnewpipe:NewPipeExtractor:", ignoreCase = true) -> "GNU GPL, version 3 or later"
        id.startsWith("com.github.teamnewpipe:nanojson:", ignoreCase = true) -> apache
        id.startsWith("org.jellyfin.media3:") -> "GNU GPL, version 3"
        id.startsWith("com.android.tools:desugar_jdk_libs") -> "GNU GPL, version 2, with the Classpath Exception"
        id.startsWith("org.mozilla:") -> "Mozilla Public License 2.0"
        id.startsWith("org.jsoup:") -> "MIT License"
        id.startsWith("org.checkerframework:") -> "MIT License"
        id.startsWith("io.github.peerless2012:") -> "MIT License"
        id.startsWith("com.google.protobuf:") -> "BSD 3-Clause License"
        listOf(
            "androidx.", "org.jetbrains", "org.jspecify:", "com.squareup.", "io.coil-kt:", "com.google.accompanist:", "com.google.guava:",
            "com.google.code.findbugs:", "com.google.auto.value:", "com.google.dagger:", "com.google.errorprone:", "com.google.j2objc:", "javax.inject:", "jakarta.inject:", "com.google.zxing:", "dev.chrisbanes.", "com.caverock:",
        ).any { id.startsWith(it) } -> apache
        else -> throw GradleException("No licence recorded for $id: add it to buildSrc/src/main/kotlin/LicenceNotices.kt")
    }

    @TaskAction
    fun write() {
        val dir = outputDirectory.get().asFile.resolve("licences")
        dir.deleteRecursively()
        dir.mkdirs()
        val byName = texts.files.associateBy { it.name }
        // The texts are hard-wrapped for a terminal; a line that runs on is rejoined so the screen wraps it once.
        val runsOn = Regex("(?<=[^\\n]{55,200}\\S)[ \\t]*\\n(?=[A-Za-z(\"'])")
        fun text(name: String) = byName.getValue(name).readText().replace("\r\n", "\n").replace(runsOn, " ")
        val list = libraries.get().filterNot { it.substringBeforeLast(':').endsWith("-bom") }.sorted()
        val documents = listOf(
            "About ${appName.get()}" to about.get().replace("{v}", version.get()),
            "Libraries in this app" to list.groupBy(::licenceOf).toSortedMap().entries.joinToString("\n\n") { (licence, ids) ->
                licence + "\n" + ids.joinToString("\n")
            } + "\n\n" + alsoIn.get(),
        ) + pages.get().map { it.substringBefore('|') to text(it.substringAfter('|')) }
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

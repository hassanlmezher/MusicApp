package com.musicapp.player.data

import android.content.Context
import kotlinx.serialization.decodeFromString
import java.io.File

/**
 * Offline files in app-private storage (`filesDir/Offline/<track>/`):
 * `audio.m4a`, `cover.jpg`, `lyrics.lrc` and `track.json`. No size or count limit.
 */
object LocalStore {
    lateinit var root: File
        private set

    fun init(context: Context) {
        root = File(context.filesDir, "Offline").apply { mkdirs() }
    }

    fun safe(id: String): String = id.replace(Regex("[^A-Za-z0-9._-]"), "_")

    fun folder(id: String): File = File(root, safe(id))
    fun audioFile(id: String): File = File(folder(id), "audio.m4a")
    fun artworkFile(id: String): File = File(folder(id), "cover.jpg")
    fun lyricsFile(id: String): File = File(folder(id), "lyrics.lrc")
    fun metadataFile(id: String): File = File(folder(id), "track.json")

    fun isDownloaded(id: String): Boolean = metadataFile(id).exists() && audioFile(id).length() > 0

    fun localArtwork(id: String): File? = artworkFile(id).takeIf { it.exists() && it.length() > 0 }

    fun loadLyrics(id: String): Lyrics? {
        val file = lyricsFile(id)
        if (!file.exists()) return null
        return runCatching { LyricsService.fromFile(file.readText()) }.getOrNull()?.takeIf { !it.isEmpty }
    }

    /** Every downloaded song, newest first. */
    fun downloadedTracks(): List<Track> =
        (root.listFiles() ?: emptyArray())
            .filter { File(it, "track.json").exists() && File(it, "audio.m4a").length() > 0 }
            .sortedByDescending { File(it, "track.json").lastModified() }
            .mapNotNull { dir ->
                runCatching { Http.json.decodeFromString<Track>(File(dir, "track.json").readText()) }.getOrNull()
            }

    fun delete(id: String) {
        folder(id).deleteRecursively()
    }

    fun sizeBytes(): Long = root.walkTopDown().filter { it.isFile }.sumOf { it.length() }
}

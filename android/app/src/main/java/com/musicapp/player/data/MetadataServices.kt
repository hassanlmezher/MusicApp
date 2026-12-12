package com.musicapp.player.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import okhttp3.HttpUrl.Companion.toHttpUrl
import kotlin.math.abs

/** Time-synced lyrics from lrclib.net (free, no key). */
object LyricsService {

    @Serializable
    data class LrcLibRecord(
        val duration: Double? = null,
        val instrumental: Boolean? = null,
        val plainLyrics: String? = null,
        val syncedLyrics: String? = null,
    ) {
        val hasContent: Boolean
            get() = !syncedLyrics.isNullOrBlank() || !plainLyrics.isNullOrBlank() || instrumental == true
    }

    suspend fun lyrics(track: Track): Lyrics? = fetchRaw(track)?.toLyrics()

    /** Raw LRC text (synced if available, else plain) for saving next to a download. */
    suspend fun rawLrc(track: Track): String? {
        val rec = fetchRaw(track) ?: return null
        return rec.syncedLyrics?.takeIf { it.isNotBlank() } ?: rec.plainLyrics?.takeIf { it.isNotBlank() }
    }

    private suspend fun fetchRaw(track: Track): LrcLibRecord? {
        // 1. Exact signature lookup.
        val exact = "https://lrclib.net/api/get".toHttpUrl().newBuilder()
            .addQueryParameter("track_name", track.title)
            .addQueryParameter("artist_name", track.artist)
            .addQueryParameter("album_name", track.album)
            .addQueryParameter("duration", "${Math.round(track.duration)}")
            .build()
        runCatching { Http.json.decodeFromString<LrcLibRecord>(Http.getString(exact)) }
            .getOrNull()?.takeIf { it.hasContent }?.let { return it }

        // 2. Fuzzy search, prefer synced and the closest duration.
        val search = "https://lrclib.net/api/search".toHttpUrl().newBuilder()
            .addQueryParameter("track_name", cleanTitle(track.title))
            .addQueryParameter("artist_name", track.artist)
            .build()
        val results = runCatching { Http.json.decodeFromString<List<LrcLibRecord>>(Http.getString(search)) }
            .getOrNull() ?: return null
        return results.filter { it.hasContent }.minByOrNull {
            (if (it.syncedLyrics != null) 0.0 else 1000.0) + abs((it.duration ?: 0.0) - track.duration)
        }
    }

    private fun LrcLibRecord.toLyrics(): Lyrics = Lyrics(
        synced = syncedLyrics?.let(::parse) ?: emptyList(),
        plain = plainLyrics,
        instrumental = instrumental == true,
    )

    /** Removes "(feat. …)", "[Remastered]" and " - Live" style suffixes. */
    fun cleanTitle(title: String): String {
        var t = title
        for (open in listOf("(", "[", " - ")) {
            val i = t.indexOf(open)
            if (i > 0) t = t.substring(0, i)
        }
        return t.trim()
    }

    private val stamp = Regex("""\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)]""")

    /** Parses "[mm:ss.xx] text" lines (several timestamps per line supported). */
    fun parse(lrc: String): List<LyricLine> {
        val out = mutableListOf<Pair<Double, String>>()
        for (raw in lrc.lines()) {
            val matches = stamp.findAll(raw).toList()
            if (matches.isEmpty()) continue
            val text = raw.substring(matches.last().range.last + 1).trim()
            for (m in matches) {
                val min = m.groupValues[1].toDoubleOrNull() ?: continue
                val sec = m.groupValues[2].replace(':', '.').toDoubleOrNull() ?: continue
                out += (min * 60 + sec) to text
            }
        }
        return out.sortedBy { it.first }.mapIndexed { i, (time, text) -> LyricLine(i, time, text) }
    }

    /** Synced lyrics from a saved .lrc file; plain text if it has no timestamps. */
    fun fromFile(text: String): Lyrics {
        val synced = parse(text)
        return Lyrics(synced = synced, plain = if (synced.isEmpty()) text else null)
    }
}

/** High-resolution cover art from the iTunes Search API. */
object ArtworkService {

    @Serializable
    data class ItunesResponse(val results: List<Result> = emptyList()) {
        @Serializable
        data class Result(val artistName: String? = null, val artworkUrl100: String? = null)
    }

    suspend fun bestArtworkUrl(track: Track): String? {
        val url = "https://itunes.apple.com/search".toHttpUrl().newBuilder()
            .addQueryParameter("term", "${track.artist} ${LyricsService.cleanTitle(track.title)}")
            .addQueryParameter("entity", "song")
            .addQueryParameter("limit", "5")
            .build()
        val response = runCatching { Http.json.decodeFromString<ItunesResponse>(Http.getString(url)) }
            .getOrNull() ?: return null
        val artistKey = track.artist.lowercase()
        val match = response.results.firstOrNull { (it.artistName ?: "").lowercase().contains(artistKey) }
        return match?.artworkUrl100?.replace("100x100bb", "1400x1400bb")
    }
}

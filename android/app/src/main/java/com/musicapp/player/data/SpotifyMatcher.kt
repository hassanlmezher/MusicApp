package com.musicapp.player.data

import kotlinx.coroutines.CancellationException
import java.text.Normalizer
import kotlin.math.abs

/** Converts Spotify metadata to a normal app track. A missing Deezer entry never drops a song. */
object SpotifyMatcher {
    data class Result(val track: Track, val matched: Boolean)

    private val versionWords = listOf(
        "remix", "live", "acoustic", "instrumental", "remaster", "edit", "version", "mix", "sped up", "slowed",
    )

    suspend fun match(song: SpotifyTrack): Result {
        if (!song.isrc.isNullOrBlank()) {
            val exact = optional { DeezerApi.trackByIsrc(song.isrc) }
            if (exact != null && (song.duration <= 0 || exact.duration <= 0 || abs(exact.duration - song.duration) < 15)) {
                return Result(exact, true)
            }
        }
        val core = LyricsService.cleanTitle(song.title)
        val fielded = "track:\"${core.replace('"', ' ')}\" artist:\"${song.primaryArtist.replace('"', ' ')}\""
        val first = optional { DeezerApi.searchTracks(fielded, 10) }.orEmpty()
        best(first, song)?.let { return Result(it, true) }
        val loose = optional { DeezerApi.searchTracks("${song.primaryArtist} $core", 15) }.orEmpty()
        best(loose, song)?.let { return Result(it, true) }

        val fallback = fallback(song)
        val artwork = optional { ArtworkService.bestArtworkUrl(fallback) }
        return Result(fallback.copy(artworkUrl = artwork, artworkSmallUrl = artwork), false)
    }

    private suspend fun <T> optional(request: suspend () -> T): T? = try {
        request()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    internal fun fallback(song: SpotifyTrack): Track = Track(
        id = "sp-${song.id}",
        title = song.title,
        artist = song.primaryArtist.ifBlank { "Unknown Artist" },
        duration = song.duration,
        explicit = song.explicit,
    )

    internal fun best(candidates: List<Track>, song: SpotifyTrack): Track? = candidates
        .mapNotNull { candidate -> score(candidate, song)?.let { candidate to it } }
        .filter { it.second <= 25.0 }
        .minByOrNull { it.second }?.first

    /** Lower is better; null means the title or duration is clearly different. */
    internal fun score(candidate: Track, song: SpotifyTrack): Double? {
        val wanted = normalize(song.title)
        val found = normalize(candidate.title)
        val wantedCore = normalize(LyricsService.cleanTitle(song.title)).ifEmpty { wanted }
        val foundCore = normalize(LyricsService.cleanTitle(candidate.title)).ifEmpty { found }
        if (wantedCore.isEmpty() || foundCore.isEmpty()) return null

        var score = when {
            wanted == found -> 0.0
            wantedCore == foundCore -> 4.0
            (foundCore.contains(wantedCore) || wantedCore.contains(foundCore)) &&
                minOf(wantedCore.length, foundCore.length) >= 8 &&
                minOf(wantedCore.length, foundCore.length).toDouble() /
                    maxOf(wantedCore.length, foundCore.length) >= 0.6 -> 12.0
            else -> return null
        }
        val wantedLower = song.title.lowercase()
        val foundLower = candidate.title.lowercase()
        for (word in versionWords) if (word in wantedLower != (word in foundLower)) score += 8

        val artist = normalize(candidate.artist)
        val artists = song.artists.map(::normalize).filter { it.isNotEmpty() }
        if (artist.isNotEmpty() && artists.isNotEmpty() && artists.none {
                it == artist || it.contains(artist) || artist.contains(it)
            }) score += 18

        if (song.duration > 0 && candidate.duration > 0) {
            val difference = abs(song.duration - candidate.duration)
            if (difference > 20) return null
            score += difference * 0.75
        }
        return score
    }

    private fun normalize(text: String): String = Normalizer.normalize(text.lowercase(), Normalizer.Form.NFD)
        .replace(Regex("\\p{M}+"), "")
        .filter { it.isLetterOrDigit() }
}

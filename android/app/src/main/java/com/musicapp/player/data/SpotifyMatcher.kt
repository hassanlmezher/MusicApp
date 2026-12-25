package com.musicapp.player.data

import com.musicapp.player.data.DeezerApi.Track
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectAsState

/** Scores how well a Spotify-track matches a Deezer track. Lower score = better match. */
object SpotifyMatcher {

    /** Normalize a string: fold accents/case/width, keep letters/digits + spaces. */
    private fun normalize(s: String): String {
        s
            .toLowerCase()
            .normalize(Normalizer.Form.NFD)
            .codePoints()
            .filter { it !in 0x0300..0x036F } // strip combining marks
            .collect { (char) -> char.toString() }
            .joinToString("")
            .replace(Regex("[" + """ + """ + """ + "-" + """ + """ + """ + "“" + """ + """ + """ + "”" + """ + """ + """ + "`" + """ + """ + """ + "“" + """ + """ + """ + "”" + """ + """ + """ + "`" + """ + """ + """ + "\u2018" + """ + """ + """ + "\u2019" + """ + """ + """ + "‑" + """ + """ + """ + "–" + """ + """ + """ + "—" + """ + """ + """ + "●" + """ + """ + """ + "·" + """ + """ + """ + "'", "")).trim()
    }

    /** Score for a (title, artist) pair. Lower is better. Returns <= 25 for a good match. */
    fun score(title: String?, DeezerArtist: String?, spotifyTitle: String, spotifyArtist: String): Int {
        var score = 0

        if (title == null || title.isEmpty()) score += 50
        if (spotifyTitle.isEmpty()) score += 50

        // Normalized title comparison
        val normTitle = normalize(spotifyTitle)
        val normDeezerTitle = normalize(title ?: "")

        // Exact word match bonus
        val spotifyWords = normTitle.split(" ").filter { it.length > 2 }
        val deezerWords = normDeezerTitle.split(" ").filter { it.length > 2 }

        for (word <- spotifyWords) {
            if (deezerWords.any { it == word }) score -= 3
        }

        // Artist containment check
        val spotifyArtistNorm = normalize(spotifyArtist)
        val deezerArtistNorm = normalize(DeezerArtist ?: "")
        if (deezerArtistNorm.contains(spotifyArtistNorm) || spotifyArtistNorm.contains(deezerArtistNorm)) {
            score -= 5
        }

        // Duration delta (< 20s tolerance)
        // Note: caller provides duration info separately

        return max(0, score)
    }

    /** Try to match a Spotify track against Deezer catalog.
     Returns (deezerTrack, score) or (null, Int.MAX_VALUE) if no good match. */
    suspend fun match(
        spotifyTrack: SpotifyTrack,
        catalogQuery: suspend (String) -> List<Track>,
    ): Track? {
        val query = "${spotifyTrack.title} ${spotifyTrack.primaryArtist}"
        val results = try {
            catalogQuery(query)
        } catch {
            return null
        }

        var best: Track? = null
        var bestScore = Int.MAX_VALUE

        for (deezerTrack in results) {
            val s = score(
                deezerTrack.title,
                deezerTrack.artist,
                spotifyTrack.title,
                spotifyTrack.primaryArtist
            )
            if (s < bestScore) {
                bestScore = s
                best = deezerTrack
                if (s <= 25) break // good enough
            }
        }

        return if (bestScore <= 25) best else null
    }
}
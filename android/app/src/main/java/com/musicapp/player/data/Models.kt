package com.musicapp.player.data

import kotlinx.serialization.Serializable
import java.util.UUID

/** A single song. Metadata comes from the Deezer public catalog; ids look like "dz-3135556". */
@Serializable
data class Track(
    val id: String,
    val title: String,
    val artist: String,
    val album: String = "",
    val artistId: Long? = null,
    val albumId: Long? = null,
    /** Duration in seconds. */
    val duration: Double = 0.0,
    val artworkUrl: String? = null,
    val artworkSmallUrl: String? = null,
    val explicit: Boolean = false,
)

@Serializable
data class Album(
    val id: Long,
    val title: String,
    val artist: String,
    val artistId: Long? = null,
    val coverUrl: String? = null,
    val coverSmallUrl: String? = null,
    val trackCount: Int? = null,
    val releaseDate: String? = null,
)

@Serializable
data class Artist(
    val id: Long,
    val name: String,
    val pictureUrl: String? = null,
    val pictureSmallUrl: String? = null,
    val fanCount: Long? = null,
)

@Serializable
data class Playlist(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val tracks: List<Track> = emptyList(),
    val created: Long = System.currentTimeMillis(),
)

data class LyricLine(val index: Int, val time: Double, val text: String)

data class Lyrics(
    val synced: List<LyricLine>,
    val plain: String?,
    val instrumental: Boolean = false,
) {
    val isEmpty: Boolean get() = synced.isEmpty() && plain.isNullOrBlank()
}

enum class RepeatMode { OFF, ALL, ONE }

/** "3:07" style formatting for seconds. */
fun Double.mmss(): String {
    if (isNaN() || isInfinite() || this < 0) return "0:00"
    val total = toInt()
    return "%d:%02d".format(total / 60, total % 60)
}

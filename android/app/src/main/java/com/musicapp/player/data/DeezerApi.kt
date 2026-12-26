package com.musicapp.player.data

import kotlinx.coroutines.delay
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import java.io.IOException

/** Thin client for the public, key-less Deezer catalog API (metadata and artwork only). */
object DeezerApi {
    private const val BASE = "https://api.deezer.com/"

    suspend fun searchTracks(query: String, limit: Int = 40): List<Track> =
        page<DzTrack>("search", mapOf("q" to query, "limit" to "$limit")).map { it.toTrack() }

    suspend fun trackByIsrc(isrc: String): Track = get<DzTrack>(url("track/isrc:$isrc")).toTrack()

    suspend fun searchAlbums(query: String, limit: Int = 40): List<Album> =
        page<DzAlbum>("search/album", mapOf("q" to query, "limit" to "$limit")).map { it.toAlbum() }

    suspend fun searchArtists(query: String, limit: Int = 40): List<Artist> =
        page<DzArtist>("search/artist", mapOf("q" to query, "limit" to "$limit")).map { it.toArtist() }

    suspend fun chartTracks(limit: Int = 50): List<Track> =
        page<DzTrack>("chart/0/tracks", mapOf("limit" to "$limit")).map { it.toTrack() }

    suspend fun chartAlbums(limit: Int = 25): List<Album> =
        page<DzAlbum>("chart/0/albums", mapOf("limit" to "$limit")).map { it.toAlbum() }

    /** Album with its full track list. */
    suspend fun album(id: Long): Pair<Album, List<Track>> {
        val dz: DzAlbum = get(url("album/$id"))
        return dz.toAlbum() to (dz.tracks?.data ?: emptyList()).map { it.toTrack(fallbackAlbum = dz) }
    }

    suspend fun artist(id: Long): Artist = get<DzArtist>(url("artist/$id")).toArtist()

    suspend fun artistTopTracks(id: Long, limit: Int = 25): List<Track> =
        page<DzTrack>("artist/$id/top", mapOf("limit" to "$limit")).map { it.toTrack() }

    suspend fun artistAlbums(id: Long, limit: Int = 50): List<Album> =
        page<DzAlbum>("artist/$id/albums", mapOf("limit" to "$limit")).map { it.toAlbum().copy(artistId = id) }

    /** Artists Deezer considers similar to this one. */
    suspend fun relatedArtists(id: Long, limit: Int = 12): List<Artist> =
        page<DzArtist>("artist/$id/related", mapOf("limit" to "$limit")).map { it.toArtist() }

    /** A radio mix seeded by this artist (their songs plus similar artists'). */
    suspend fun artistRadio(id: Long, limit: Int = 25): List<Track> =
        page<DzTrack>("artist/$id/radio", mapOf("limit" to "$limit")).map { it.toTrack() }

    // region Plumbing

    private fun url(path: String, params: Map<String, String> = emptyMap()): HttpUrl =
        (BASE + path).toHttpUrl().newBuilder().apply {
            params.forEach { (k, v) -> addQueryParameter(k, v) }
        }.build()

    private suspend inline fun <reified T> page(path: String, params: Map<String, String>): List<T> =
        get<Page<T>>(url(path, params)).data

    private suspend inline fun <reified T> get(url: HttpUrl): T {
        var attempt = 0
        while (true) {
            val body = Http.getString(url)
            val error = runCatching { Http.json.decodeFromString<DzErrorEnvelope>(body).error }.getOrNull()
            if (error != null) {
                // Code 4 = "Quota limit exceeded" (50 requests / 5 s). Back off and retry.
                if (error.code == 4 && attempt < 4) {
                    attempt++
                    delay(1200L * attempt)
                    continue
                }
                throw IOException(error.message ?: "Deezer error")
            }
            return Http.json.decodeFromString<T>(body)
        }
    }

    // endregion

    // region DTOs

    @Serializable
    data class Page<T>(val data: List<T> = emptyList())

    @Serializable
    data class DzErrorEnvelope(val error: DzError? = null)

    @Serializable
    data class DzError(val type: String? = null, val message: String? = null, val code: Int? = null)

    @Serializable
    data class DzArtistRef(
        val id: Long,
        val name: String = "",
    )

    @Serializable
    data class DzAlbumRef(
        val id: Long,
        val title: String = "",
        @SerialName("cover_small") val coverSmall: String? = null,
        @SerialName("cover_medium") val coverMedium: String? = null,
        @SerialName("cover_xl") val coverXl: String? = null,
    )

    @Serializable
    data class DzTracks(val data: List<DzTrack> = emptyList())

    @Serializable
    data class DzTrack(
        val id: Long,
        val title: String = "",
        val duration: Double? = null,
        @SerialName("explicit_lyrics") val explicitLyrics: Boolean? = null,
        val artist: DzArtistRef? = null,
        val album: DzAlbumRef? = null,
    ) {
        fun toTrack(fallbackAlbum: DzAlbum? = null): Track = Track(
            id = "dz-$id",
            title = title,
            artist = artist?.name ?: fallbackAlbum?.artist?.name ?: "Unknown Artist",
            album = album?.title ?: fallbackAlbum?.title ?: "",
            artistId = artist?.id ?: fallbackAlbum?.artist?.id,
            albumId = album?.id ?: fallbackAlbum?.id,
            duration = duration ?: 0.0,
            artworkUrl = album?.coverXl ?: fallbackAlbum?.coverXl,
            artworkSmallUrl = album?.coverMedium ?: album?.coverSmall ?: fallbackAlbum?.coverMedium,
            explicit = explicitLyrics ?: false,
        )
    }

    @Serializable
    data class DzAlbum(
        val id: Long,
        val title: String = "",
        @SerialName("cover_small") val coverSmall: String? = null,
        @SerialName("cover_medium") val coverMedium: String? = null,
        @SerialName("cover_xl") val coverXl: String? = null,
        @SerialName("nb_tracks") val nbTracks: Int? = null,
        @SerialName("release_date") val releaseDate: String? = null,
        val artist: DzArtistRef? = null,
        val tracks: DzTracks? = null,
    ) {
        fun toAlbum(): Album = Album(
            id = id,
            title = title,
            artist = artist?.name ?: "",
            artistId = artist?.id,
            coverUrl = coverXl,
            coverSmallUrl = coverMedium ?: coverSmall,
            trackCount = nbTracks,
            releaseDate = releaseDate,
        )
    }

    @Serializable
    data class DzArtist(
        val id: Long,
        val name: String = "",
        @SerialName("picture_medium") val pictureMedium: String? = null,
        @SerialName("picture_xl") val pictureXl: String? = null,
        @SerialName("nb_fan") val nbFan: Long? = null,
    ) {
        fun toArtist(): Artist = Artist(
            id = id,
            name = name,
            pictureUrl = pictureXl,
            pictureSmallUrl = pictureMedium,
            fanCount = nbFan,
        )
    }

    // endregion
}

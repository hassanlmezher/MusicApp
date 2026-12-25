package com.musicapp.player.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializer
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Encodable
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException
import java.util.concurrent.TimeUnit

/** Spotify Track metadata matching Deezer Track structure. */
@Serializable
data class SpotifyTrack(
    val id: String,
    val title: String,
    val artists: List<String>,
    val duration: Double, // in seconds
    val explicit: Boolean,
    val isrc: String?,
    val primaryArtist: String
        get() = artists.firstOrNull() ?: ""
)

/** Spotify Playlist metadata. */
@Serializable
data class SpotifyPlaylist(
    val id: String,
    val name: String,
    val owner: String?,
    val tracks: List<SpotifyTrack>,
    val mayBeTruncated: Boolean,
    val notice: String?
)

object SpotifyImport {

    private const val SPOTIFY_EMBED_BASE = "https://open.spotify.com/embed/playlist/"
    private const val SPOTIFY_WEB_API = "https://api.spotify.com/v1/playlists/"

    /** Fetch playlist data from Spotify embed page (public, no auth required). */
    suspend fun fetchPlaylistFromEmbed(link: String): SpotifyPlaylist? {
        val url = parseSpotifyUrl(link)
        if (url == null) return null

        val embedUrl = SPOTIFY_EMBED_BASE + url.id
        return withContext(Dispatchers.IO) {
            try {
                val client = OkHttpClient.Builder()
                    .connectTimeout(15, TimeUnit.SECONDS)
                    .readTimeout(30, TimeUnit.SECONDS)
                    .followRedirects(true)
                    .build()

                val request = Request.Builder()
                    .url(embedUrl)
                    .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0")
                    .build()
                val response = client.newCall(request).execute()
                if (!response.isSuccessful) return null
                val html = response.body?.string() ?: return null

                // Find __NEXT_DATA__ script tag
                var startIdx = html.indexOf("\"__NEXT_DATA__\"")
                if (startIdx < 0) return null
                startIdx = html.indexOf("<script>", startIdx)
                if (startIdx < 0) return null
                val scriptStart = html.indexOf(">", startIdx) + 1
                val scriptEnd = html.indexOf("</script>", scriptStart)
                if (scriptEnd < 0) return null

                val jsonStr = html.substring(scriptStart, scriptEnd)
                val data = kotlinx.serialization.json.Json.decodeFromString<SpotifyJsonRoot>(jsonStr)

                // Navigate: props.pageProps.state.data.entity.trackList
                val entity = data.props?.pageProps?.state?.data?.entity
                if (entity == null) return null

                val trackList = entity.trackList
                if (trackList == null || trackList.tracks.isEmpty()) return null

                val tracks = trackList.tracks.map { track ->
                    SpotifyTrack(
                        id = track.id,
                        title = track.title,
                        artists = track.artists?.map { it.name } ?: emptyList(),
                        duration = track.duration / 1000.0, // ms to seconds
                        explicit = track.explicit,
                        isrc = track.isrc
                    )
                }

                SpotifyPlaylist(
                    id = url.id,
                    name = entity.name ?: url.id,
                    owner = entity.owner?.name,
                    tracks = tracks,
                    mayBeTruncated = trackList?.maybeTruncated ?? false,
                    notice = trackList?.notice
                )
            } catch (e: Exception) {
                e.printStackTrace()
                null
            }
        }
    }

    /** Parse Spotify URL to extract playlist ID. */
    private fun parseSpotifyUrl(link: String): Option<String> {
        // Handle various Spotify URL formats
        // open.spotify.com/playlist/{22-char id}
        // spotify:playlist:{id}
        // bare 22-char id
        // spotify.link short links

        val idPattern = """[a-zA-Z0-9]{22}"""
        val regex = Regex("""
            (?:open\\.spotify\\.com/playlist/|spotify:playlist:|spotify\\.link/|)
            ($idPattern)
        """.trimMargin())

        val match = regex.matchIn(link)
        return if (match.matches()) match.groupValues[1] else null
    }

    /** Spotify JSON types decoded from __NEXT_DATA__ */
    @Serializable
    private data class SpotifyJsonRoot(
        val props: SpotifyJsonProps?,
    )

    @Serializable
    private data class SpotifyJsonProps(
        val pageProps: SpotifyJsonPageProps?,
    )

    @Serializable
    private data class SpotifyJsonPageProps(
        val state: SpotifyJsonState?,
    )

    @Serializable
    private data class SpotifyJsonState(
        val data: SpotifyJsonData?,
    )

    @Serializable
    private data class SpotifyJsonData(
        val entity: SpotifyJsonEntity?,
    )

    @Serializable
    private data class SpotifyJsonEntity(
        val name: String?,
        val owner: SpotifyJsonOwner?,
        val trackList: SpotifyJsonTrackList?,
    )

    @Serializable
    private data class SpotifyJsonOwner(
        val name: String?,
    )

    @Serializable
    private data class SpotifyJsonTrackList(
        val maybeTruncated: Boolean,
        val notice: String?,
        val tracks: List<SpotifyJsonTrack>,
    )

    @Serializable
    private data class SpotifyJsonTrack(
        val id: String,
        val title: String,
        val artists: List<SpotifyJsonArtist>,
        val duration: Int, // in milliseconds
        val explicit: Boolean,
        val isrc: String?,
    )

    @Serializable
    private data class SpotifyJsonArtist(
        val name: String,
    )
}

/** Option type for Kotlin serialization. */
private sealed class Option<T> {
    data class Some<T>(val value: T) : Option<T>()
    case object None : Option<Nothing>
}

/** Parse from JSON string, returns None if missing/null. */
private fun <T> KSerializer<T>.decodeOptional(json: String, decoder: Decoder): Option<T> {
    try {
        val obj = KSerializer<T>.decode(decoder, json)
        return Option.Some(obj)
    } catch {
        return Option.None
    }
}
package com.musicapp.player.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import okhttp3.OkHttpClient
import okhttp3.Request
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
) {
    val primaryArtist: String
        get() = artists.firstOrNull() ?: ""
}

/** Spotify Playlist metadata. */
@Serializable
data class SpotifyPlaylist(
    val id: String,
    val name: String,
    val owner: String?,
    val tracks: List<SpotifyTrack>,
    val mayBeTruncated: Boolean,
    val notice: String?,
)

object SpotifyImport {

    private const val SPOTIFY_EMBED_BASE = "https://open.spotify.com/embed/playlist/"

    /** Fetch playlist data from Spotify embed page (public, no auth required). */
    suspend fun fetchPlaylistFromEmbed(link: String): SpotifyPlaylist? {
        val playlistId = parseSpotifyPlaylistId(link) ?: return null

        val embedUrl = SPOTIFY_EMBED_BASE + playlistId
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
                if (!response.isSuccessful) return@withContext null
                val html = response.body?.string() ?: return@withContext null

                // Find __NEXT_DATA__ script tag
                var startIdx = html.indexOf("\"__NEXT_DATA__\"")
                if (startIdx < 0) return@withContext null
                startIdx = html.indexOf("<script>", startIdx)
                if (startIdx < 0) return@withContext null
                val scriptStart = html.indexOf(">", startIdx) + 1
                val scriptEnd = html.indexOf("</script>", scriptStart)
                if (scriptEnd < 0) return@withContext null

                val jsonStr = html.substring(scriptStart, scriptEnd)
                val data = Http.json.decodeFromString<SpotifyJsonRoot>(jsonStr)

                // Navigate: props.pageProps.state.data.entity.trackList
                val entity = data.props?.pageProps?.state?.data?.entity ?: return@withContext null

                val trackList = entity.trackList ?: return@withContext null
                if (trackList.tracks.isEmpty()) return@withContext null

                val tracks = trackList.tracks.map { track ->
                    SpotifyTrack(
                        id = track.id,
                        title = track.title,
                        artists = track.artists.map { it.name },
                        duration = track.duration / 1000.0, // ms to seconds
                        explicit = track.explicit,
                        isrc = track.isrc,
                    )
                }

                SpotifyPlaylist(
                    id = playlistId,
                    name = entity.name ?: playlistId,
                    owner = entity.owner?.name,
                    tracks = tracks,
                    mayBeTruncated = trackList.maybeTruncated,
                    notice = trackList.notice,
                )
            } catch (e: Exception) {
                e.printStackTrace()
                null
            }
        }
    }

    /** Parse Spotify URL to extract playlist ID. */
    fun parseSpotifyPlaylistId(link: String): String? {
        val idPattern = "[a-zA-Z0-9]{22}"
        val regex = Regex("(?:open\\.spotify\\.com/playlist/|spotify:playlist:|spotify\\.link/)?($idPattern)")
        val match = regex.find(link.trim())
        return match?.groupValues?.getOrNull(1)
    }

    /** Spotify JSON types decoded from __NEXT_DATA__ */
    @Serializable
    data class SpotifyJsonRoot(
        val props: SpotifyJsonProps? = null,
    )

    @Serializable
    data class SpotifyJsonProps(
        val pageProps: SpotifyJsonPageProps? = null,
    )

    @Serializable
    data class SpotifyJsonPageProps(
        val state: SpotifyJsonState? = null,
    )

    @Serializable
    data class SpotifyJsonState(
        val data: SpotifyJsonData? = null,
    )

    @Serializable
    data class SpotifyJsonData(
        val entity: SpotifyJsonEntity? = null,
    )

    @Serializable
    data class SpotifyJsonEntity(
        val name: String? = null,
        val owner: SpotifyJsonOwner? = null,
        val trackList: SpotifyJsonTrackList? = null,
    )

    @Serializable
    data class SpotifyJsonOwner(
        val name: String? = null,
    )

    @Serializable
    data class SpotifyJsonTrackList(
        val maybeTruncated: Boolean = false,
        val notice: String? = null,
        val tracks: List<SpotifyJsonTrack> = emptyList(),
    )

    @Serializable
    data class SpotifyJsonTrack(
        val id: String = "",
        val title: String = "",
        val artists: List<SpotifyJsonArtist> = emptyList(),
        val duration: Int = 0, // in milliseconds
        val explicit: Boolean = false,
        val isrc: String? = null,
    )

    @Serializable
    data class SpotifyJsonArtist(
        val name: String = "",
    )
}

package com.musicapp.player.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.Request
import java.io.IOException
import java.net.URI

/** Spotify metadata only. Imported songs use the same playback path as search results. */
data class SpotifyTrack(
    val id: String,
    val title: String,
    val artists: List<String>,
    val duration: Double,
    val explicit: Boolean,
    val isrc: String? = null,
) {
    val primaryArtist: String get() = artists.firstOrNull().orEmpty()
}

data class SpotifyPlaylist(
    val id: String,
    val name: String,
    val owner: String?,
    val tracks: List<SpotifyTrack>,
    val mayBeTruncated: Boolean,
    val notice: String? = null,
)

object SpotifyImport {
    private const val EMBED_LIMIT = 100
    private val bareId = Regex("^[A-Za-z0-9]{22}$")
    private val playlistPath = Regex("(?:open\\.spotify\\.com/(?:intl-[a-zA-Z-]+/)?playlist/|spotify:playlist:)([A-Za-z0-9]{22})(?![A-Za-z0-9])")
    private val nextData = Regex("<script\\b[^>]*\\bid=[\"']__NEXT_DATA__[\"'][^>]*>(.*?)</script>", RegexOption.DOT_MATCHES_ALL)

    fun parseSpotifyPlaylistId(link: String): String? {
        val text = link.trim()
        return if (bareId.matches(text)) text else playlistPath.find(text)?.groupValues?.get(1)
    }

    fun isSpotifyLink(link: String): Boolean =
        parseSpotifyPlaylistId(link) != null || shortLink(link) != null

    suspend fun fetchPlaylist(link: String): SpotifyPlaylist = withContext(Dispatchers.IO) {
        val id = parseSpotifyPlaylistId(link) ?: resolveShortLink(link)
            ?: throw IllegalArgumentException("Paste a Spotify playlist link from Share → Copy link.")
        val request = Request.Builder()
            .url("https://open.spotify.com/embed/playlist/$id")
            .header("User-Agent", Http.USER_AGENT)
            .build()
        Http.client.newCall(request).execute().use { response ->
            if (response.code == 404) throw IOException("Playlist not found. Make sure it's public.")
            if (!response.isSuccessful) throw IOException("Spotify returned HTTP ${response.code}.")
            parseEmbedHtml(id, response.body?.string() ?: throw IOException("Spotify returned an empty page."))
        }
    }

    private fun shortLink(input: String): String? {
        val candidate = Regex("https://spotify\\.link/[A-Za-z0-9_-]+", RegexOption.IGNORE_CASE)
            .find(input)?.value ?: return null
        val uri = runCatching { URI(candidate) }.getOrNull() ?: return null
        return candidate.takeIf { uri.host.equals("spotify.link", ignoreCase = true) }
    }

    private fun resolveShortLink(input: String): String? {
        val url = shortLink(input) ?: return null
        val request = Request.Builder().url(url).header("User-Agent", Http.USER_AGENT).build()
        return Http.client.newCall(request).execute().use { response ->
            parseSpotifyPlaylistId(response.request.url.toString())
                ?: response.body?.string()?.let(::parseSpotifyPlaylistId)
        }
    }

    /** The public embed page exposes at most 100 songs in entity.trackList[]. */
    internal fun parseEmbedHtml(id: String, html: String): SpotifyPlaylist {
        val json = nextData.find(html)?.groupValues?.get(1)
            ?: throw IOException("Couldn't read this playlist from Spotify.")
        val root = runCatching { Http.json.parseToJsonElement(json) }.getOrNull() as? JsonObject
            ?: throw IOException("Couldn't read this playlist from Spotify.")
        val entity = root.objectAt("props")?.objectAt("pageProps")?.objectAt("state")
            ?.objectAt("data")?.objectAt("entity")
            ?: throw IOException("Couldn't read this playlist from Spotify.")
        val items = entity["trackList"] as? JsonArray
            ?: throw IOException("Couldn't read this playlist from Spotify.")
        val tracks = items.mapNotNull { element ->
            val item = element as? JsonObject ?: return@mapNotNull null
            if (item.string("entityType")?.let { it != "track" } == true) return@mapNotNull null
            val uri = item.string("uri") ?: return@mapNotNull null
            val title = item.string("title")?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            val trackId = uri.substringAfterLast(':').takeIf { bareId.matches(it) } ?: return@mapNotNull null
            SpotifyTrack(
                id = trackId,
                title = title,
                artists = item.string("subtitle").orEmpty().split(",\u00a0")
                    .map { it.replace('\u00a0', ' ').trim() }.filter { it.isNotEmpty() },
                duration = (item["duration"]?.jsonPrimitive?.intOrNull ?: 0) / 1000.0,
                explicit = item["isExplicit"]?.jsonPrimitive?.booleanOrNull ?: false,
            )
        }
        if (tracks.isEmpty()) throw IOException("This playlist has no songs.")
        return SpotifyPlaylist(
            id = id,
            name = entity.string("name") ?: entity.string("title") ?: "Spotify Playlist",
            owner = entity.string("subtitle"),
            tracks = tracks,
            mayBeTruncated = tracks.size >= EMBED_LIMIT,
        )
    }

    private fun JsonObject.objectAt(key: String): JsonObject? = this[key] as? JsonObject
    private fun JsonObject.string(key: String): String? = this[key]?.jsonPrimitive?.contentOrNull
}

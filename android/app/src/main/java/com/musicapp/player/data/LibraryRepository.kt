package com.musicapp.player.data

import android.content.Context
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString

private val Context.libraryStore by preferencesDataStore(name = "library")

/** Per-artist listening count, keyed by Deezer artist ID. */
@Serializable
data class ArtistStat(val id: Long, val name: String, val plays: Int, val lastPlayed: Long)

/** On-device listening history used for Home recommendations. Never leaves the phone. */
@Serializable
data class ListeningStats(
    val artists: Map<Long, ArtistStat> = emptyMap(),
    val trackPlays: Map<String, Int> = emptyMap(),
)

data class ArtistSeed(val id: Long, val name: String)

/** Liked songs, playlists, recently played and play counts, stored with Jetpack DataStore. */
class LibraryRepository(private val context: Context, private val scope: CoroutineScope) {

    private val likedKey = stringPreferencesKey("liked")
    private val playlistsKey = stringPreferencesKey("playlists")
    private val recentKey = stringPreferencesKey("recent")
    private val statsKey = stringPreferencesKey("stats")

    private val _liked = MutableStateFlow<List<Track>>(emptyList())
    private val _playlists = MutableStateFlow<List<Playlist>>(emptyList())
    private val _recent = MutableStateFlow<List<Track>>(emptyList())
    private val _stats = MutableStateFlow(ListeningStats())
    private val _loaded = MutableStateFlow(false)

    val liked: StateFlow<List<Track>> = _liked.asStateFlow()
    val playlists: StateFlow<List<Playlist>> = _playlists.asStateFlow()
    val recent: StateFlow<List<Track>> = _recent.asStateFlow()
    val stats: StateFlow<ListeningStats> = _stats.asStateFlow()
    val loaded: StateFlow<Boolean> = _loaded.asStateFlow()

    init {
        scope.launch {
            val prefs = context.libraryStore.data.first()
            _liked.value = decode(prefs, likedKey) ?: emptyList()
            _playlists.value = decode(prefs, playlistsKey) ?: emptyList()
            _recent.value = decode(prefs, recentKey) ?: emptyList()
            _stats.value = decode(prefs, statsKey) ?: ListeningStats()
            _loaded.value = true
        }
    }

    private inline fun <reified T> decode(prefs: Preferences, key: Preferences.Key<String>): T? =
        prefs[key]?.let { runCatching { Http.json.decodeFromString<T>(it) }.getOrNull() }

    // region Likes

    fun isLiked(track: Track): Boolean = _liked.value.any { it.id == track.id }

    fun toggleLike(track: Track) {
        val current = _liked.value
        _liked.value = if (current.any { it.id == track.id }) current.filterNot { it.id == track.id }
        else listOf(track) + current
        save(likedKey, Http.json.encodeToString(_liked.value))
    }

    // endregion

    // region Recently played and play counts

    /** Called once each time a song starts playing. */
    fun markPlayed(track: Track) {
        _recent.value = (listOf(track) + _recent.value.filterNot { it.id == track.id }).take(30)
        save(recentKey, Http.json.encodeToString(_recent.value))

        val s = _stats.value
        val plays = s.trackPlays + (track.id to ((s.trackPlays[track.id] ?: 0) + 1))
        val artists = track.artistId?.let { id ->
            val old = s.artists[id]
            s.artists + (id to ArtistStat(id, track.artist, (old?.plays ?: 0) + 1, System.currentTimeMillis()))
        } ?: s.artists
        _stats.value = ListeningStats(artists, plays)
        save(statsKey, Http.json.encodeToString(_stats.value))
    }

    /** True when this phone has any play, like or download history at all. */
    fun hasHistory(downloaded: List<Track>): Boolean =
        _stats.value.trackPlays.isNotEmpty() || _liked.value.isNotEmpty() || downloaded.isNotEmpty()

    /**
     * The phone's top artists, scored from plays, likes and downloads.
     * A like counts as 3 plays and a download as 2, because both are deliberate choices.
     */
    fun topArtists(count: Int, downloaded: List<Track>): List<ArtistSeed> {
        val score = HashMap<Long, Double>()
        val names = HashMap<Long, String>()
        val stats = _stats.value
        for (stat in stats.artists.values) {
            score[stat.id] = (score[stat.id] ?: 0.0) + stat.plays
            names[stat.id] = stat.name
        }
        for (t in _liked.value) t.artistId?.let { score[it] = (score[it] ?: 0.0) + 3; names.putIfAbsent(it, t.artist) }
        for (t in downloaded) t.artistId?.let { score[it] = (score[it] ?: 0.0) + 2; names.putIfAbsent(it, t.artist) }
        return score.entries
            .sortedWith(
                compareByDescending<Map.Entry<Long, Double>> { it.value }
                    .thenByDescending { stats.artists[it.key]?.lastPlayed ?: 0L },
            )
            .take(count)
            .mapNotNull { e -> names[e.key]?.let { ArtistSeed(e.key, it) } }
    }

    // endregion

    // region Playlists

    fun createPlaylist(name: String, tracks: List<Track> = emptyList()): Playlist {
        val p = Playlist(name = name.trim().ifEmpty { "New Playlist" }, tracks = tracks)
        _playlists.value = listOf(p) + _playlists.value
        savePlaylists()
        return p
    }

    fun playlist(id: String): Playlist? = _playlists.value.firstOrNull { it.id == id }

    fun renamePlaylist(id: String, name: String) = updatePlaylist(id) { it.copy(name = name) }

    fun deletePlaylist(id: String) {
        _playlists.value = _playlists.value.filterNot { it.id == id }
        savePlaylists()
    }

    fun addToPlaylist(id: String, tracks: List<Track>) = updatePlaylist(id) { p ->
        val existing = p.tracks.map { it.id }.toSet()
        p.copy(tracks = p.tracks + tracks.filterNot { it.id in existing })
    }

    fun removeFromPlaylist(id: String, trackId: String) = updatePlaylist(id) { p ->
        p.copy(tracks = p.tracks.filterNot { it.id == trackId })
    }

    private fun updatePlaylist(id: String, change: (Playlist) -> Playlist) {
        _playlists.value = _playlists.value.map { if (it.id == id) change(it) else it }
        savePlaylists()
    }

    private fun savePlaylists() = save(playlistsKey, Http.json.encodeToString(_playlists.value))

    // endregion

    private fun save(key: Preferences.Key<String>, value: String) {
        scope.launch { context.libraryStore.edit { it[key] = value } }
    }
}

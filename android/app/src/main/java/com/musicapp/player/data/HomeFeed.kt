package com.musicapp.player.data

import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Home screen content. With local history it builds "Suggested for You" and
 * "More Like <Artist>" from this phone's top three artists; with no play, like or
 * download history at all it falls back to Deezer's global chart.
 */
class HomeFeed(
    private val library: LibraryRepository,
    private val downloads: DownloadManager,
) {
    data class MoreLike(val seed: ArtistSeed, val tracks: List<Track>, val artists: List<Artist>)

    data class State(
        val isPersonalized: Boolean = false,
        val suggested: List<Track> = emptyList(),
        val moreLike: List<MoreLike> = emptyList(),
        val chartTracks: List<Track> = emptyList(),
        val chartAlbums: List<Album> = emptyList(),
        val error: String? = null,
        val isLoading: Boolean = false,
    ) {
        val isEmpty: Boolean get() = suggested.isEmpty() && moreLike.isEmpty() && chartTracks.isEmpty()
        val fallbackTracks: List<Track> get() = if (isPersonalized) suggested else chartTracks
    }

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()
    private var lastSeeds: List<ArtistSeed> = emptyList()

    suspend fun load(force: Boolean = false) {
        val downloaded = downloads.downloaded.value
        if (!library.hasHistory(downloaded)) return loadCharts(force)
        val seeds = library.topArtists(3, downloaded)
        if (seeds.isEmpty()) return loadCharts(force) // history without any Deezer artist ID
        val current = _state.value
        if (!force && current.isPersonalized && seeds == lastSeeds && current.suggested.isNotEmpty()) return

        _state.value = current.copy(isLoading = true)
        val known = library.stats.value.trackPlays.keys + library.liked.value.map { it.id }

        val perSeed = coroutineScope {
            seeds.map { seed ->
                async {
                    val radio = async { runCatching { DeezerApi.artistRadio(seed.id, 30) }.getOrDefault(emptyList()) }
                    val related = async { runCatching { DeezerApi.relatedArtists(seed.id, 10) }.getOrDefault(emptyList()) }
                    var tracks = radio.await()
                    if (tracks.isEmpty()) tracks = runCatching { DeezerApi.artistTopTracks(seed.id, 20) }.getOrDefault(emptyList())
                    Triple(seed, tracks, related.await())
                }
            }.awaitAll()
        }

        // "More Like <Artist>": top songs from the artists most similar to each seed.
        val shelves = coroutineScope {
            perSeed.map { (seed, radio, related) ->
                async {
                    val songs = related.take(5).flatMap { artist ->
                        runCatching { DeezerApi.artistTopTracks(artist.id, 3) }.getOrDefault(emptyList()).take(2)
                    }
                    var fresh = songs.filterNot { it.id in known }
                    if (fresh.size < 4) fresh = songs
                    if (fresh.isEmpty()) fresh = radio.filter { it.artistId != seed.id }.take(10)
                    if (fresh.isEmpty() && related.isEmpty()) null else MoreLike(seed, fresh, related)
                }
            }.awaitAll().filterNotNull()
        }

        // "Suggested for You": the three radios interleaved, songs already played left out.
        val radios = perSeed.map { it.second }
        val seen = HashSet<String>()
        val mix = mutableListOf<Track>()
        for (i in 0 until (radios.maxOfOrNull { it.size } ?: 0)) {
            for (radio in radios) {
                val t = radio.getOrNull(i) ?: continue
                if (t.id !in known && seen.add(t.id)) mix += t
            }
        }
        if (mix.size < 10) radios.flatten().forEach { if (seen.add(it.id)) mix += it }

        if (mix.isEmpty() && shelves.isEmpty()) {
            // Offline or Deezer unreachable: keep what we had.
            _state.value = _state.value.copy(
                isLoading = false,
                error = if (_state.value.isEmpty) "Couldn't load your recommendations. Pull to retry." else null,
            )
            return
        }
        lastSeeds = seeds
        _state.value = State(isPersonalized = true, suggested = mix.take(30), moreLike = shelves)
    }

    private suspend fun loadCharts(force: Boolean) {
        val current = _state.value
        if (!force && current.chartTracks.isNotEmpty() && !current.isPersonalized) return
        _state.value = current.copy(isLoading = true)
        val (tracks, albums) = coroutineScope {
            val t = async { runCatching { DeezerApi.chartTracks() }.getOrNull() }
            val a = async { runCatching { DeezerApi.chartAlbums() }.getOrNull() }
            t.await() to a.await()
        }
        val chart = tracks ?: current.chartTracks
        _state.value = State(
            isPersonalized = false,
            chartTracks = chart,
            chartAlbums = albums ?: current.chartAlbums,
            error = if (chart.isEmpty()) "Couldn't load charts. Pull to retry." else null,
        )
    }
}

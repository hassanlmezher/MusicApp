package com.musicapp.player.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.CloudOff
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.musicapp.player.AppGraph
import com.musicapp.player.data.Album
import com.musicapp.player.data.Artist
import com.musicapp.player.data.DeezerApi
import com.musicapp.player.data.Track
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

/** Header shared by album, artist, playlist, liked and downloads screens. */
@Composable
fun DetailHeader(
    title: String,
    subtitle: String,
    model: Any?,
    circular: Boolean = false,
    tracks: List<Track>,
    showDownloadAll: Boolean = true,
) {
    val nav = LocalNav.current
    Box(
        Modifier
            .fillMaxWidth()
            .background(Brush.verticalGradient(listOf(AppColors.Accent.copy(alpha = 0.35f), AppColors.Background))),
    ) {
        IconButton(onClick = { nav.popBackStack() }, modifier = Modifier.statusBarsPadding().padding(4.dp)) {
            Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = Color.White)
        }
        Column(
            Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .padding(top = 48.dp, bottom = 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Artwork(model, Modifier.size(210.dp), corner = 14.dp, circular = circular)
            Spacer(Modifier.height(16.dp))
            Text(
                title,
                style = MaterialTheme.typography.headlineMedium,
                color = Color.White,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(horizontal = 24.dp),
            )
            Text(subtitle, color = AppColors.Secondary, modifier = Modifier.padding(top = 4.dp))
            Spacer(Modifier.height(14.dp))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                if (showDownloadAll && tracks.isNotEmpty()) {
                    IconButton(onClick = { AppGraph.downloads.download(tracks) }) {
                        Icon(Icons.Rounded.Download, "Download all", tint = Color.White)
                    }
                }
                PlayButton { if (tracks.isNotEmpty()) AppGraph.playback.play(tracks, 0) }
                IconButton(onClick = { if (tracks.isNotEmpty()) AppGraph.playback.play(tracks.shuffled(), 0) }) {
                    Icon(Icons.Rounded.Shuffle, "Shuffle", tint = Color.White)
                }
            }
        }
    }
}

@Composable
fun AlbumScreen(id: Long) {
    var album by remember { mutableStateOf<Album?>(null) }
    var tracks by remember { mutableStateOf<List<Track>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(id) {
        runCatching { DeezerApi.album(id) }
            .onSuccess { (a, t) -> album = a; tracks = t }
            .onFailure { error = it.message }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
        item {
            DetailHeader(
                album?.title ?: "",
                listOfNotNull(album?.artist, album?.releaseDate?.take(4)).joinToString(" · "),
                album?.coverUrl ?: album?.coverSmallUrl,
                tracks = tracks,
            )
        }
        loadingOrError(album == null, error)
        itemsIndexed(tracks, key = { _, t -> t.id }) { i, t ->
            TrackRow(t, index = i + 1, showArtwork = false, onClick = { AppGraph.playback.play(tracks, i) })
        }
    }
}

@Composable
fun ArtistScreen(id: Long) {
    val nav = LocalNav.current
    var artist by remember { mutableStateOf<Artist?>(null) }
    var top by remember { mutableStateOf<List<Track>>(emptyList()) }
    var albums by remember { mutableStateOf<List<Album>>(emptyList()) }
    var related by remember { mutableStateOf<List<Artist>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(id) {
        try {
            coroutineScope {
                val a = async { DeezerApi.artist(id) }
                val t = async { DeezerApi.artistTopTracks(id, 10) }
                val al = async { runCatching { DeezerApi.artistAlbums(id) }.getOrDefault(emptyList()) }
                val r = async { runCatching { DeezerApi.relatedArtists(id, 12) }.getOrDefault(emptyList()) }
                artist = a.await(); top = t.await(); albums = al.await(); related = r.await()
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message
        }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        item {
            DetailHeader(
                artist?.name ?: "",
                artist?.fanCount?.let { "%,d fans".format(it) } ?: "",
                artist?.pictureUrl ?: artist?.pictureSmallUrl,
                circular = true,
                tracks = top,
            )
        }
        loadingOrError(artist == null, error)
        if (top.isNotEmpty()) item { SectionHeader("Popular", modifier = Modifier.padding(top = 8.dp)) }
        itemsIndexed(top, key = { _, t -> t.id }) { i, t ->
            TrackRow(t, index = i + 1, onClick = { AppGraph.playback.play(top, i) })
        }
        if (albums.isNotEmpty()) {
            item {
                Spacer(Modifier.height(16.dp))
                Shelf("Albums") {
                    items(albums, key = { it.id }) { a ->
                        CoverCard(a.title, a.releaseDate?.take(4) ?: "", a.coverSmallUrl ?: a.coverUrl) { nav.navigate("album/${a.id}") }
                    }
                }
            }
        }
        if (related.isNotEmpty()) {
            item {
                Spacer(Modifier.height(16.dp))
                Shelf("Fans also like") {
                    items(related, key = { it.id }) { a ->
                        CoverCard(a.name, "Artist", a.pictureSmallUrl ?: a.pictureUrl, width = 120.dp, circular = true) {
                            nav.navigate("artist/${a.id}")
                        }
                    }
                }
            }
        }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.loadingOrError(loading: Boolean, error: String?) {
    if (!loading) return
    item {
        Box(Modifier.fillMaxWidth().padding(30.dp), contentAlignment = Alignment.Center) {
            if (error != null) EmptyState(Icons.Rounded.CloudOff, "Couldn't load", error)
            else CircularProgressIndicator(color = AppColors.Accent)
        }
    }
}


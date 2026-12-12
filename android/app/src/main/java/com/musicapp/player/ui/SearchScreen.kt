package com.musicapp.player.ui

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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.musicapp.player.AppGraph
import com.musicapp.player.data.Album
import com.musicapp.player.data.Artist
import com.musicapp.player.data.DeezerApi
import com.musicapp.player.data.Track
import kotlinx.coroutines.delay

private enum class Scope(val label: String) { SONGS("Songs"), ALBUMS("Albums"), ARTISTS("Artists") }

@Composable
fun SearchScreen() {
    val nav = LocalNav.current
    var query by rememberSaveable { mutableStateOf("") }
    var scope by rememberSaveable { mutableStateOf(Scope.SONGS) }
    var tracks by androidx.compose.runtime.remember { mutableStateOf<List<Track>>(emptyList()) }
    var albums by androidx.compose.runtime.remember { mutableStateOf<List<Album>>(emptyList()) }
    var artists by androidx.compose.runtime.remember { mutableStateOf<List<Artist>>(emptyList()) }
    var loading by androidx.compose.runtime.remember { mutableStateOf(false) }
    var error by androidx.compose.runtime.remember { mutableStateOf<String?>(null) }

    LaunchedEffect(query, scope) {
        val q = query.trim()
        if (q.isEmpty()) {
            tracks = emptyList(); albums = emptyList(); artists = emptyList(); error = null
            return@LaunchedEffect
        }
        delay(320) // debounce typing
        loading = true
        try {
            when (scope) {
                Scope.SONGS -> tracks = DeezerApi.searchTracks(q)
                Scope.ALBUMS -> albums = DeezerApi.searchAlbums(q)
                Scope.ARTISTS -> artists = DeezerApi.searchArtists(q)
            }
            error = null
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message ?: "Search failed"
        } finally {
            loading = false
        }
    }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Text(
            "Search",
            style = MaterialTheme.typography.displaySmall,
            color = Color.White,
            modifier = Modifier.padding(start = 20.dp, top = 12.dp, bottom = 10.dp),
        )
        TextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            placeholder = { Text("Songs, albums, artists") },
            leadingIcon = { Icon(Icons.Rounded.Search, null) },
            trailingIcon = {
                if (query.isNotEmpty()) IconButton(onClick = { query = "" }) { Icon(Icons.Rounded.Close, "Clear") }
            },
            shape = RoundedCornerShape(14.dp),
            colors = TextFieldDefaults.colors(
                focusedContainerColor = Color.White.copy(alpha = 0.1f),
                unfocusedContainerColor = Color.White.copy(alpha = 0.08f),
                focusedIndicatorColor = Color.Transparent,
                unfocusedIndicatorColor = Color.Transparent,
                cursorColor = AppColors.Accent,
            ),
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp),
        )
        Row(
            Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Scope.entries.forEach { s ->
                FilterChip(
                    selected = scope == s,
                    onClick = { scope = s },
                    label = { Text(s.label, fontWeight = FontWeight.SemiBold) },
                    colors = FilterChipDefaults.filterChipColors(
                        selectedContainerColor = AppColors.Accent,
                        selectedLabelColor = Color.White,
                    ),
                )
            }
        }

        Box(Modifier.fillMaxSize()) {
            val empty = when (scope) {
                Scope.SONGS -> tracks.isEmpty()
                Scope.ALBUMS -> albums.isEmpty()
                Scope.ARTISTS -> artists.isEmpty()
            }
            when {
                query.isBlank() -> EmptyState(Icons.Rounded.Search, "Find your music", "Search the full Deezer catalog.")
                error != null && empty -> EmptyState(Icons.Rounded.Search, "Search failed", error ?: "")
                loading && empty -> CircularProgressIndicator(Modifier.align(Alignment.TopCenter).padding(30.dp), color = AppColors.Accent)
                !loading && empty -> EmptyState(Icons.Rounded.Search, "No results", "Try another spelling.")
                else -> LazyColumn(contentPadding = PaddingValues(bottom = 24.dp)) {
                    when (scope) {
                        Scope.SONGS -> itemsIndexed(tracks, key = { _, t -> t.id }) { i, t ->
                            TrackRow(t, onClick = { AppGraph.playback.play(tracks, i) })
                        }
                        Scope.ALBUMS -> items(albums, key = { it.id }) { a ->
                            ListRow(a.title, a.artist, a.coverSmallUrl ?: a.coverUrl, circular = false) {
                                nav.navigate("album/${a.id}")
                            }
                        }
                        Scope.ARTISTS -> items(artists, key = { it.id }) { a ->
                            ListRow(a.name, a.fanCount?.let { "%,d fans".format(it) } ?: "Artist", a.pictureSmallUrl ?: a.pictureUrl, circular = true) {
                                nav.navigate("artist/${a.id}")
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun ListRow(title: String, subtitle: String, model: Any?, circular: Boolean, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Artwork(model, Modifier.size(56.dp), corner = 8.dp, circular = circular)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, color = Color.White, fontWeight = FontWeight.SemiBold, maxLines = 1)
            Spacer(Modifier.height(2.dp))
            Text(subtitle, color = AppColors.Secondary, maxLines = 1)
        }
    }
}

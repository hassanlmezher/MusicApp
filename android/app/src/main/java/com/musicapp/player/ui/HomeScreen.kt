package com.musicapp.player.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CloudOff
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.musicapp.player.AppGraph
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.Locale

@Composable
fun HomeScreen(openSearch: () -> Unit) {
    val nav = LocalNav.current
    val feed by AppGraph.home.state.collectAsState()
    val recent by AppGraph.library.recent.collectAsState()
    val liked by AppGraph.library.liked.collectAsState()
    val downloaded by AppGraph.downloads.downloaded.collectAsState()
    val loaded by AppGraph.library.loaded.collectAsState()
    val playback = AppGraph.playback
    val scope = rememberCoroutineScope()
    var refreshing by remember { mutableStateOf(false) }

    // Reload when the library finishes loading and whenever the top artists may have changed.
    LaunchedEffect(loaded, liked.size, downloaded.size, recent.firstOrNull()?.id) {
        if (loaded) AppGraph.home.load()
    }

    PullToRefreshBox(
        isRefreshing = refreshing,
        onRefresh = {
            scope.launch {
                refreshing = true
                AppGraph.home.load(force = true)
                refreshing = false
            }
        },
        modifier = Modifier
            .fillMaxSize()
            .background(
                Brush.verticalGradient(
                    0f to AppColors.Accent.copy(alpha = 0.28f),
                    0.35f to AppColors.Background,
                ),
            ),
    ) {
        LazyColumn(
            contentPadding = PaddingValues(bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(26.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            item { Greeting(openSearch) }

            item {
                Row(
                    Modifier.padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    QuickTile("Liked Songs", "${liked.size} songs", Icons.Rounded.Favorite, Modifier.weight(1f)) {
                        nav.navigate("liked")
                    }
                    QuickTile("Downloads", "${downloaded.size} offline", Icons.Rounded.Download, Modifier.weight(1f)) {
                        nav.navigate("downloads")
                    }
                }
            }

            if (recent.isNotEmpty()) {
                item {
                    Shelf("Jump back in") {
                        itemsIndexed(recent.take(15), key = { _, t -> "r-" + t.id }) { i, t ->
                            TrackCard(t, width = 140.dp) { playback.play(recent, i) }
                        }
                    }
                }
            }

            if (feed.isPersonalized) {
                if (feed.suggested.isNotEmpty()) {
                    item {
                        Shelf("Suggested for You", "Based on what you play on this phone") {
                            itemsIndexed(feed.suggested, key = { _, t -> "s-" + t.id }) { i, t ->
                                TrackCard(t) { playback.play(feed.suggested, i) }
                            }
                        }
                    }
                }
                items(feed.moreLike, key = { "m-" + it.seed.id }) { shelf ->
                    Shelf("More Like ${shelf.seed.name}") {
                        itemsIndexed(shelf.tracks, key = { _, t -> "ml-" + t.id }) { i, t ->
                            TrackCard(t, width = 140.dp) { playback.play(shelf.tracks, i) }
                        }
                        items(shelf.artists.take(8), key = { "ma-" + it.id }) { a ->
                            CoverCard(a.name, "Artist", a.pictureSmallUrl ?: a.pictureUrl, width = 120.dp, circular = true) {
                                nav.navigate("artist/${a.id}")
                            }
                        }
                    }
                }
            } else if (feed.chartTracks.isNotEmpty()) {
                item { SectionHeader("Top 50 right now", "Play a few songs and this becomes yours") }
                itemsIndexed(feed.chartTracks.take(20), key = { _, t -> "c-" + t.id }) { i, t ->
                    TrackRow(t, index = i + 1, onClick = { playback.play(feed.chartTracks, i) })
                }
                if (feed.chartAlbums.isNotEmpty()) {
                    item {
                        Shelf("Albums everyone's playing") {
                            items(feed.chartAlbums, key = { "ca-" + it.id }) { album ->
                                CoverCard(album.title, album.artist, album.coverSmallUrl ?: album.coverUrl) {
                                    nav.navigate("album/${album.id}")
                                }
                            }
                        }
                    }
                }
            }

            if (feed.isEmpty) {
                item {
                    val error = feed.error
                    if (error != null) {
                        EmptyState(Icons.Rounded.CloudOff, "Can't reach Deezer", error)
                    } else {
                        Box(Modifier.fillMaxWidth().height(160.dp), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator(color = AppColors.Accent)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Greeting(openSearch: () -> Unit) {
    val hour = LocalTime.now().hour
    val greeting = when (hour) {
        in 5..11 -> "Good morning"
        in 12..16 -> "Good afternoon"
        in 17..21 -> "Good evening"
        else -> "Up late"
    }
    val date = LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.getDefault())).uppercase()
    Row(
        Modifier
            .statusBarsPadding()
            .padding(start = 20.dp, end = 20.dp, top = 12.dp),
        verticalAlignment = Alignment.Bottom,
    ) {
        Column(Modifier.weight(1f)) {
            Text(date, style = CapsLabel, color = AppColors.Secondary)
            Text(greeting, style = MaterialTheme.typography.displaySmall, color = Color.White)
        }
        Box(
            Modifier
                .size(42.dp)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.1f))
                .clickable(onClick = openSearch),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Rounded.Search, "Search", tint = Color.White) }
    }
}

@Composable
private fun QuickTile(title: String, subtitle: String, icon: ImageVector, modifier: Modifier, onClick: () -> Unit) {
    Row(
        modifier
            .clip(RoundedCornerShape(12.dp))
            .background(Color.White.copy(alpha = 0.07f))
            .clickable(onClick = onClick),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier
                .size(54.dp)
                .background(AppColors.AccentGradient),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, null, tint = Color.White) }
        Spacer(Modifier.size(10.dp))
        Column {
            Text(title, fontWeight = FontWeight.Bold, fontSize = 14.sp, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle, fontSize = 12.sp, color = AppColors.Secondary, maxLines = 1)
        }
    }
}

/** Big play button used on detail screens. */
@Composable
fun PlayButton(onClick: () -> Unit) {
    Box(
        Modifier
            .size(54.dp)
            .clip(CircleShape)
            .background(AppColors.Accent)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(Icons.Rounded.PlayArrow, "Play", tint = Color.White, modifier = Modifier.size(30.dp)) }
}

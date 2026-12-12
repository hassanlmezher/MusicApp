package com.musicapp.player.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.DownloadDone
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Subtitles
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.musicapp.player.AppGraph
import com.musicapp.player.data.DownloadManager
import com.musicapp.player.data.LocalStore
import com.musicapp.player.data.Lyrics
import com.musicapp.player.data.LyricsService
import com.musicapp.player.data.RepeatMode
import com.musicapp.player.data.Track
import com.musicapp.player.data.mmss
import kotlinx.coroutines.delay

/** Polls the player position while [active]. */
@Composable
private fun rememberPosition(active: Boolean): Long {
    var position by remember { mutableLongStateOf(AppGraph.playback.positionMs) }
    LaunchedEffect(active) {
        while (true) {
            position = AppGraph.playback.positionMs
            delay(if (active) 200 else 1000)
        }
    }
    return position
}

@Composable
fun MiniPlayer(onOpen: () -> Unit) {
    val playback = AppGraph.playback
    val track by playback.current.collectAsState()
    val isPlaying by playback.isPlaying.collectAsState()
    val loading by playback.isLoading.collectAsState()
    val t = track ?: return
    val (main, _) = rememberArtworkColors(t)
    val tint by animateColorAsState(main, tween(600), label = "mini")
    val position = rememberPosition(isPlaying)
    val duration = playback.durationMs.coerceAtLeast(1L)

    Column(
        Modifier
            .padding(horizontal = 8.dp, vertical = 4.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(Brush.horizontalGradient(listOf(tint.copy(alpha = 0.55f), Color(0xFF1C1C1E))))
            .clickable(onClick = onOpen),
    ) {
        Row(Modifier.padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
            TrackArtwork(t, Modifier.size(44.dp), corner = 8.dp)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(t.title, color = Color.White, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(t.artist, color = Color.White.copy(alpha = 0.7f), fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (loading && !isPlaying) {
                CircularProgressIndicator(Modifier.size(22.dp).padding(2.dp), strokeWidth = 2.dp, color = Color.White)
            } else {
                IconButton(onClick = { playback.togglePlayPause() }) {
                    Icon(if (isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (isPlaying) "Pause" else "Play", tint = Color.White)
                }
            }
            IconButton(onClick = { playback.next() }) { Icon(Icons.Rounded.SkipNext, "Next", tint = Color.White) }
        }
        LinearProgressIndicator(
            progress = { (position.toFloat() / duration).coerceIn(0f, 1f) },
            modifier = Modifier.fillMaxWidth().height(2.dp),
            color = Color.White,
            trackColor = Color.White.copy(alpha = 0.15f),
        )
    }
}

@Composable
fun NowPlayingScreen(onClose: () -> Unit) {
    val playback = AppGraph.playback
    val track by playback.current.collectAsState()
    val isPlaying by playback.isPlaying.collectAsState()
    val loading by playback.isLoading.collectAsState()
    val shuffle by playback.shuffle.collectAsState()
    val repeat by playback.repeat.collectAsState()
    val liked by AppGraph.library.liked.collectAsState()
    val states by AppGraph.downloads.states.collectAsState()
    var showLyrics by remember { mutableStateOf(false) }
    var showQueue by remember { mutableStateOf(false) }
    val nav = LocalNav.current
    val t = track ?: return

    // Adaptive background from the cover (local file first, so it works offline).
    val (main, second) = rememberArtworkColors(t)
    val top by animateColorAsState(main, tween(900), label = "top")
    val bottom by animateColorAsState(second, tween(900), label = "bottom")

    val position = rememberPosition(isPlaying)
    val duration = playback.durationMs.coerceAtLeast(1L)
    var scrubbing by remember { mutableStateOf(false) }
    var scrub by remember { mutableFloatStateOf(0f) }

    Box(
        Modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(listOf(top.copy(alpha = 0.95f), bottom, Color(0xFF070709))))
            // Swallow taps so they don't reach the screen underneath.
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {},
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .padding(horizontal = 24.dp),
        ) {
            Row(Modifier.fillMaxWidth().padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onClose) { Icon(Icons.Rounded.KeyboardArrowDown, "Close", tint = Color.White, modifier = Modifier.size(32.dp)) }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("PLAYING FROM", style = CapsLabel, color = Color.White.copy(alpha = 0.7f))
                    Text(t.album.ifEmpty { t.artist }, color = Color.White, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                IconButton(onClick = { showQueue = true }) { Icon(Icons.AutoMirrored.Rounded.QueueMusic, "Queue", tint = Color.White) }
            }

            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                AnimatedContent(showLyrics, transitionSpec = { fadeIn(tween(250)) togetherWith fadeOut(tween(200)) }, label = "lyrics") { lyricsOn ->
                    if (lyricsOn) {
                        LyricsPanel(t, position)
                    } else {
                        val scale by animateFloatAsState(if (isPlaying) 1f else 0.86f, tween(450), label = "art")
                        TrackArtwork(
                            t,
                            Modifier
                                .fillMaxWidth(scale)
                                .aspectRatio(1f)
                                .shadow(24.dp, RoundedCornerShape(16.dp)),
                            corner = 16.dp,
                            large = true,
                        )
                    }
                }
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(t.title, color = Color.White, fontSize = 24.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(
                        t.artist,
                        color = Color.White.copy(alpha = 0.75f),
                        fontSize = 17.sp,
                        maxLines = 1,
                        modifier = Modifier.clickable {
                            t.artistId?.let { id -> onClose(); nav.navigate("artist/$id") }
                        },
                    )
                }
                val downloadState = states[t.id]
                IconButton(onClick = { AppGraph.downloads.toggle(t) }) {
                    when (downloadState) {
                        is DownloadManager.State.Downloaded -> Icon(Icons.Rounded.DownloadDone, "Downloaded", tint = Color.White)
                        is DownloadManager.State.Downloading -> CircularProgressIndicator(
                            progress = { downloadState.progress }, modifier = Modifier.size(22.dp), strokeWidth = 2.dp, color = Color.White,
                        )
                        is DownloadManager.State.Queued -> CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp, color = Color.White)
                        else -> Icon(Icons.Rounded.Download, "Download", tint = Color.White)
                    }
                }
                val isLiked = liked.any { it.id == t.id }
                IconButton(onClick = { AppGraph.library.toggleLike(t) }) {
                    Icon(
                        if (isLiked) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                        if (isLiked) "Unlike" else "Like",
                        tint = if (isLiked) AppColors.Accent else Color.White,
                    )
                }
            }

            Slider(
                value = if (scrubbing) scrub else (position.toFloat() / duration).coerceIn(0f, 1f),
                onValueChange = { scrubbing = true; scrub = it },
                onValueChangeFinished = { playback.seekTo((scrub * duration).toLong()); scrubbing = false },
                colors = SliderDefaults.colors(
                    thumbColor = Color.White,
                    activeTrackColor = Color.White,
                    inactiveTrackColor = Color.White.copy(alpha = 0.2f),
                ),
            )
            Row(Modifier.fillMaxWidth()) {
                val shown = if (scrubbing) (scrub * duration).toLong() else position
                Text((shown / 1000.0).mmss(), color = Color.White.copy(alpha = 0.7f), fontSize = 12.sp)
                Spacer(Modifier.weight(1f))
                Text("-" + ((duration - shown).coerceAtLeast(0) / 1000.0).mmss(), color = Color.White.copy(alpha = 0.7f), fontSize = 12.sp)
            }

            Row(
                Modifier.fillMaxWidth().padding(vertical = 10.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = { playback.toggleShuffle() }) {
                    Icon(Icons.Rounded.Shuffle, "Shuffle", tint = if (shuffle) AppColors.Accent else Color.White.copy(alpha = 0.8f))
                }
                IconButton(onClick = { playback.previous() }, modifier = Modifier.size(56.dp)) {
                    Icon(Icons.Rounded.SkipPrevious, "Previous", tint = Color.White, modifier = Modifier.size(40.dp))
                }
                Box(
                    Modifier
                        .size(76.dp)
                        .clip(CircleShape)
                        .background(Color.White)
                        .clickable { playback.togglePlayPause() },
                    contentAlignment = Alignment.Center,
                ) {
                    if (loading && !isPlaying) CircularProgressIndicator(Modifier.size(30.dp), color = Color.Black, strokeWidth = 3.dp)
                    else Icon(
                        if (isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                        if (isPlaying) "Pause" else "Play",
                        tint = Color.Black,
                        modifier = Modifier.size(42.dp),
                    )
                }
                IconButton(onClick = { playback.next() }, modifier = Modifier.size(56.dp)) {
                    Icon(Icons.Rounded.SkipNext, "Next", tint = Color.White, modifier = Modifier.size(40.dp))
                }
                IconButton(onClick = { playback.cycleRepeat() }) {
                    Icon(
                        if (repeat == RepeatMode.ONE) Icons.Rounded.RepeatOne else Icons.Rounded.Repeat,
                        "Repeat",
                        tint = if (repeat == RepeatMode.OFF) Color.White.copy(alpha = 0.8f) else AppColors.Accent,
                    )
                }
            }

            Row(
                Modifier.fillMaxWidth().padding(bottom = 12.dp),
                horizontalArrangement = Arrangement.SpaceEvenly,
            ) {
                PillButton(Icons.Rounded.Subtitles, "Lyrics", showLyrics) { showLyrics = !showLyrics }
                PillButton(Icons.Rounded.GraphicEq, "EQ", false) { onClose(); nav.navigate("equalizer") }
            }
        }
    }

    if (showQueue) QueueSheet { showQueue = false }
}

@Composable
private fun PillButton(icon: ImageVector, label: String, active: Boolean, onClick: () -> Unit) {
    Row(
        Modifier
            .clip(RoundedCornerShape(50))
            .background(if (active) Color.White else Color.White.copy(alpha = 0.12f))
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = if (active) Color.Black else Color.White, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text(label, color = if (active) Color.Black else Color.White, fontWeight = FontWeight.SemiBold)
    }
}

/** Synced lyrics that follow playback; tap a line to jump there. Offline lyrics load first. */
@Composable
private fun LyricsPanel(track: Track, positionMs: Long) {
    var lyrics by remember(track.id) { mutableStateOf<Lyrics?>(null) }
    var loading by remember(track.id) { mutableStateOf(true) }
    LaunchedEffect(track.id) {
        lyrics = LocalStore.loadLyrics(track.id) ?: LyricsService.lyrics(track)
        loading = false
    }
    val l = lyrics
    when {
        loading -> CircularProgressIndicator(color = Color.White)
        l == null || l.isEmpty -> Text("No lyrics for this song", color = Color.White.copy(alpha = 0.7f))
        l.instrumental && l.synced.isEmpty() -> Text("♪ Instrumental ♪", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        l.synced.isEmpty() -> LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(vertical = 24.dp)) {
            item { Text(l.plain ?: "", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, lineHeight = 30.sp) }
        }
        else -> {
            val seconds = positionMs / 1000.0 + 0.25
            val active = l.synced.indexOfLast { it.time <= seconds }.coerceAtLeast(0)
            val listState = rememberLazyListState()
            LaunchedEffect(active) {
                listState.animateScrollToItem((active - 2).coerceAtLeast(0))
            }
            LazyColumn(state = listState, modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(vertical = 24.dp)) {
                itemsIndexed(l.synced, key = { _, line -> line.index }) { i, line ->
                    val alpha by animateFloatAsState(if (i == active) 1f else 0.35f, tween(300), label = "line")
                    Text(
                        line.text.ifBlank { "♪" },
                        color = Color.White.copy(alpha = alpha),
                        fontSize = 26.sp,
                        fontWeight = FontWeight.ExtraBold,
                        lineHeight = 32.sp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { AppGraph.playback.seekTo((line.time * 1000).toLong()) }
                            .padding(vertical = 8.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun QueueSheet(onDismiss: () -> Unit) {
    val queue by AppGraph.playback.queue.collectAsState()
    val current by AppGraph.playback.current.collectAsState()
    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = Color(0xFF141417)) {
        Text(
            "Up next",
            color = Color.White,
            fontSize = 22.sp,
            fontWeight = FontWeight.ExtraBold,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
        )
        LazyColumn(contentPadding = PaddingValues(bottom = 32.dp)) {
            itemsIndexed(queue, key = { i, t -> "$i-${t.id}" }) { i, t ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable { AppGraph.playback.skipTo(i) }
                        .padding(horizontal = 20.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TrackArtwork(t, Modifier.size(44.dp), corner = 8.dp)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(t.title, color = if (t.id == current?.id) AppColors.Accent else Color.White, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(t.artist, color = AppColors.Secondary, fontSize = 13.sp, maxLines = 1)
                    }
                }
            }
        }
    }
}

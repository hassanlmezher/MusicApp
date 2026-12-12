package com.musicapp.player.ui

import android.graphics.drawable.BitmapDrawable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.PlaylistAdd
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.DownloadDone
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.palette.graphics.Palette
import coil.compose.AsyncImage
import coil.imageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult
import com.musicapp.player.AppGraph
import com.musicapp.player.data.DownloadManager
import com.musicapp.player.data.LocalStore
import com.musicapp.player.data.Track
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// region Artwork

/** Local cover first (works offline), then the remote URL. */
fun artworkModel(track: Track, large: Boolean = false): Any? =
    LocalStore.localArtwork(track.id)
        ?: if (large) (track.artworkUrl ?: track.artworkSmallUrl) else (track.artworkSmallUrl ?: track.artworkUrl)

@Composable
fun Artwork(
    model: Any?,
    modifier: Modifier = Modifier,
    corner: Dp = 10.dp,
    circular: Boolean = false,
    placeholder: ImageVector = Icons.Rounded.MusicNote,
) {
    val shape = if (circular) CircleShape else RoundedCornerShape(corner)
    Box(
        modifier
            .clip(shape)
            .background(Brush3.placeholder),
        contentAlignment = Alignment.Center,
    ) {
        Icon(placeholder, null, tint = Color.White.copy(alpha = 0.35f), modifier = Modifier.size(28.dp))
        if (model != null) {
            AsyncImage(
                model = model,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

@Composable
fun TrackArtwork(track: Track, modifier: Modifier = Modifier, corner: Dp = 10.dp, large: Boolean = false) =
    Artwork(artworkModel(track, large), modifier, corner)

private object Brush3 {
    val placeholder = androidx.compose.ui.graphics.Brush.linearGradient(
        listOf(Color(0xFF2A2A30), Color(0xFF16161A)),
    )
}

/**
 * Two colours taken from the song's cover (local file first, so it works offline),
 * used for the adaptive Now Playing background.
 */
@Composable
fun rememberArtworkColors(track: Track?): Pair<Color, Color> {
    val context = LocalContext.current
    var colors by remember { mutableStateOf(AppColors.Accent to AppColors.AccentSecondary) }
    LaunchedEffect(track?.id) {
        if (track == null) return@LaunchedEffect
        val request = ImageRequest.Builder(context)
            .data(artworkModel(track))
            .allowHardware(false)
            .size(160)
            .build()
        val result = context.imageLoader.execute(request) as? SuccessResult ?: return@LaunchedEffect
        val bitmap = (result.drawable as? BitmapDrawable)?.bitmap ?: return@LaunchedEffect
        val palette = withContext(Dispatchers.Default) { Palette.from(bitmap).generate() }
        val fallback = AppColors.Accent.toArgbInt()
        val main = palette.getVibrantColor(palette.getDominantColor(fallback))
        val second = palette.getDarkMutedColor(palette.getDarkVibrantColor(main))
        colors = Color(main) to Color(second)
    }
    return colors
}

private fun Color.toArgbInt(): Int = android.graphics.Color.argb(
    (alpha * 255).toInt(), (red * 255).toInt(), (green * 255).toInt(), (blue * 255).toInt(),
)

// endregion

// region Headers and shelves

@Composable
fun SectionHeader(title: String, subtitle: String? = null, modifier: Modifier = Modifier) {
    Column(modifier.padding(horizontal = 20.dp)) {
        Text(title, style = MaterialTheme.typography.headlineSmall, color = Color.White)
        if (subtitle != null) {
            Text(subtitle, style = MaterialTheme.typography.bodyMedium, color = AppColors.Secondary)
        }
    }
}

@Composable
fun Shelf(title: String, subtitle: String? = null, content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionHeader(title, subtitle)
        LazyRow(
            contentPadding = PaddingValues(horizontal = 20.dp),
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            content = content,
        )
    }
}

@Composable
fun CoverCard(
    title: String,
    subtitle: String,
    model: Any?,
    width: Dp = 150.dp,
    circular: Boolean = false,
    nowPlaying: Boolean = false,
    onClick: () -> Unit,
) {
    Column(
        Modifier
            .width(width)
            .clickable(onClick = onClick),
        horizontalAlignment = if (circular) Alignment.CenterHorizontally else Alignment.Start,
    ) {
        Box {
            Artwork(
                model,
                Modifier.size(width),
                corner = 12.dp,
                circular = circular,
                placeholder = if (circular) Icons.Rounded.Person else Icons.Rounded.MusicNote,
            )
            if (nowPlaying) {
                Box(
                    Modifier
                        .align(Alignment.BottomEnd)
                        .padding(8.dp)
                        .size(28.dp)
                        .clip(CircleShape)
                        .background(Color.Black.copy(alpha = 0.6f)),
                    contentAlignment = Alignment.Center,
                ) { Icon(Icons.Rounded.GraphicEq, null, tint = AppColors.Accent, modifier = Modifier.size(16.dp)) }
            }
        }
        Spacer(Modifier.size(7.dp))
        Text(title, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, color = Color.White)
        Text(subtitle, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, color = AppColors.Secondary)
    }
}

@Composable
fun TrackCard(track: Track, width: Dp = 150.dp, onClick: () -> Unit) {
    val current by AppGraph.playback.current.collectAsState()
    CoverCard(track.title, track.artist, artworkModel(track), width, nowPlaying = current?.id == track.id, onClick = onClick)
}

@Composable
fun EmptyState(icon: ImageVector, title: String, message: String, modifier: Modifier = Modifier) {
    Column(
        modifier
            .fillMaxWidth()
            .padding(36.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(
            Modifier
                .size(84.dp)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.06f)),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, null, tint = AppColors.Accent, modifier = Modifier.size(34.dp)) }
        Text(title, style = MaterialTheme.typography.titleLarge, color = Color.White)
        if (message.isNotEmpty()) Text(message, color = AppColors.Secondary, fontSize = 14.sp)
    }
}

// endregion

// region Track rows

@Composable
fun TrackRow(
    track: Track,
    onClick: () -> Unit,
    index: Int? = null,
    showArtwork: Boolean = true,
    onRemove: (() -> Unit)? = null,
    removeLabel: String = "Remove",
) {
    val current by AppGraph.playback.current.collectAsState()
    val isCurrent = current?.id == track.id
    Row(
        Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (index != null) {
            Text(
                "$index",
                modifier = Modifier.width(28.dp),
                color = if (isCurrent) AppColors.Accent else AppColors.Secondary,
                fontWeight = FontWeight.Bold,
            )
        }
        if (showArtwork) {
            TrackArtwork(track, Modifier.size(50.dp), corner = 8.dp)
            Spacer(Modifier.width(12.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(
                track.title,
                color = if (isCurrent) AppColors.Accent else Color.White,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (track.explicit) {
                    Text(
                        "E",
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Black,
                        color = Color.Black,
                        modifier = Modifier
                            .padding(end = 5.dp)
                            .clip(RoundedCornerShape(2.dp))
                            .background(AppColors.Secondary)
                            .padding(horizontal = 3.dp),
                    )
                }
                Text(track.artist, color = AppColors.Secondary, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        DownloadIndicator(track)
        TrackMenu(track, onRemove, removeLabel)
    }
}

@Composable
fun DownloadIndicator(track: Track) {
    val states by AppGraph.downloads.states.collectAsState()
    when (val s = states[track.id]) {
        is DownloadManager.State.Downloaded -> Icon(
            Icons.Rounded.DownloadDone, "Downloaded", tint = AppColors.Accent, modifier = Modifier.size(18.dp),
        )
        is DownloadManager.State.Downloading -> {
            val p by animateFloatAsState(s.progress, tween(250), label = "dl")
            CircularProgressIndicator(progress = { p }, modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = AppColors.Accent)
        }
        is DownloadManager.State.Queued -> CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = AppColors.Secondary)
        is DownloadManager.State.Failed -> Icon(Icons.Rounded.ErrorOutline, s.message, tint = Color(0xFFFF9F0A), modifier = Modifier.size(18.dp))
        else -> {}
    }
}

@Composable
fun TrackMenu(track: Track, onRemove: (() -> Unit)? = null, removeLabel: String = "Remove") {
    var open by remember { mutableStateOf(false) }
    var pickPlaylist by remember { mutableStateOf(false) }
    val liked by AppGraph.library.liked.collectAsState()
    val states by AppGraph.downloads.states.collectAsState()
    val isLiked = liked.any { it.id == track.id }
    val downloaded = states[track.id] is DownloadManager.State.Downloaded

    Box {
        IconButton(onClick = { open = true }) {
            Icon(Icons.Rounded.MoreVert, "More", tint = AppColors.Secondary)
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(
                text = { Text(if (isLiked) "Remove from Liked" else "Like") },
                leadingIcon = { Icon(if (isLiked) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, null) },
                onClick = { AppGraph.library.toggleLike(track); open = false },
            )
            DropdownMenuItem(
                text = { Text("Play next") },
                leadingIcon = { Icon(Icons.Rounded.SkipNext, null) },
                onClick = { AppGraph.playback.playNext(track); open = false },
            )
            DropdownMenuItem(
                text = { Text("Add to queue") },
                leadingIcon = { Icon(Icons.AutoMirrored.Rounded.QueueMusic, null) },
                onClick = { AppGraph.playback.addToQueue(track); open = false },
            )
            DropdownMenuItem(
                text = { Text("Add to playlist") },
                leadingIcon = { Icon(Icons.AutoMirrored.Rounded.PlaylistAdd, null) },
                onClick = { open = false; pickPlaylist = true },
            )
            DropdownMenuItem(
                text = { Text(if (downloaded) "Remove download" else "Download") },
                leadingIcon = { Icon(if (downloaded) Icons.Rounded.Delete else Icons.Rounded.Download, null) },
                onClick = { AppGraph.downloads.toggle(track); open = false },
            )
            if (onRemove != null) {
                DropdownMenuItem(
                    text = { Text(removeLabel) },
                    leadingIcon = { Icon(Icons.Rounded.Delete, null) },
                    onClick = { onRemove(); open = false },
                )
            }
        }
    }
    if (pickPlaylist) PlaylistPicker(listOf(track)) { pickPlaylist = false }
}

@Composable
fun PlaylistPicker(tracks: List<Track>, onDismiss: () -> Unit) {
    val playlists by AppGraph.library.playlists.collectAsState()
    var newName by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Add to playlist") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                playlists.forEach { p ->
                    Text(
                        p.name,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .clickable { AppGraph.library.addToPlaylist(p.id, tracks); onDismiss() }
                            .padding(vertical = 10.dp, horizontal = 4.dp),
                        color = Color.White,
                    )
                }
                OutlinedTextField(
                    value = newName,
                    onValueChange = { newName = it },
                    singleLine = true,
                    label = { Text("New playlist") },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        },
        confirmButton = {
            TextButton(
                enabled = newName.isNotBlank(),
                onClick = { AppGraph.library.createPlaylist(newName, tracks); onDismiss() },
            ) { Text("Create") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

// endregion

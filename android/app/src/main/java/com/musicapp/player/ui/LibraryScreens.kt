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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.musicapp.player.AppGraph
import com.musicapp.player.data.LocalStore
import com.musicapp.player.data.SpotifyImport
import com.musicapp.player.ui.SpotifyImportScreen
import com.musicapp.player.playback.EqualizerController

@Composable
fun LibraryScreen() {
    val nav = LocalNav.current
    val liked by AppGraph.library.liked.collectAsState()
    val downloaded by AppGraph.downloads.downloaded.collectAsState()
    val playlists by AppGraph.library.playlists.collectAsState()
    var creating by remember { mutableStateOf(false) }

    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp)) {
        item {
            Row(Modifier.padding(start = 20.dp, end = 8.dp, top = 12.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Library", style = MaterialTheme.typography.displaySmall, color = Color.White, modifier = Modifier.weight(1f))
                IconButton(onClick = { creating = true }) { Icon(Icons.Rounded.Add, "New playlist", tint = Color.White) }
            }
        }
        item { LibraryLink(Icons.Rounded.Favorite, "Liked Songs", "${liked.size} songs") { nav.navigate("liked") } }
        item { LibraryLink(Icons.Rounded.Download, "Downloads", "${downloaded.size} songs offline") { nav.navigate("downloads") } }
        item { LibraryLink(Icons.Rounded.GraphicEq, "Equalizer", "7-band EQ and presets") { nav.navigate("equalizer") } }
        item { LibraryLink(Icons.Rounded.Download, "Import from Spotify", "Paste a playlist link to bring it here") {
            SpotifyImport.showImportSheet()
        } }
        item { SectionHeader("Playlists", modifier = Modifier.padding(top = 18.dp, bottom = 6.dp)) }
        if (playlists.isEmpty()) {
            item { Text("No playlists yet. Tap + to make one.", color = AppColors.Secondary, modifier = Modifier.padding(horizontal = 20.dp)) }
        }
        items(playlists, key = { it.id }) { p ->
            val cover = p.tracks.firstOrNull()?.let { artworkModel(it) }
            ListRow(p.name, "${p.tracks.size} songs", cover, circular = false) { nav.navigate("playlist/${p.id}") }
        }
    }

    if (creating) {
        var name by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { creating = false },
            title = { Text("New playlist") },
            text = { OutlinedTextField(name, { name = it }, singleLine = true, label = { Text("Name") }) },
            confirmButton = { TextButton(onClick = { AppGraph.library.createPlaylist(name); creating = false }) { Text("Create") } },
            dismissButton = { TextButton(onClick = { creating = false }) { Text("Cancel") } },
        )
    }
}

@Composable
private fun LibraryLink(icon: ImageVector, title: String, subtitle: String, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier
                .size(56.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(AppColors.AccentGradient),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, null, tint = Color.White) }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(title, color = Color.White, fontWeight = FontWeight.Bold)
            Text(subtitle, color = AppColors.Secondary, fontSize = 13.sp)
        }
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = AppColors.Secondary)
    }
}

@Composable
fun LikedScreen() {
    val liked by AppGraph.library.liked.collectAsState()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
        item {
            DetailHeader("Liked Songs", "${liked.size} songs", null, tracks = liked)
        }
        if (liked.isEmpty()) item { EmptyState(Icons.Rounded.Favorite, "No liked songs yet", "Tap the heart on any song.") }
        itemsIndexed(liked, key = { _, t -> t.id }) { i, t ->
            TrackRow(t, onClick = { AppGraph.playback.play(liked, i) }, onRemove = { AppGraph.library.toggleLike(t) }, removeLabel = "Remove from Liked")
        }
    }
}

@Composable
fun DownloadsScreen() {
    val downloaded by AppGraph.downloads.downloaded.collectAsState()
    var confirmDeleteAll by remember { mutableStateOf(false) }
    val sizeMb = remember(downloaded.size) { LocalStore.sizeBytes() / (1024 * 1024) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
        item {
            DetailHeader("Downloads", "${downloaded.size} songs · $sizeMb MB on this phone", null, tracks = downloaded, showDownloadAll = false)
        }
        if (downloaded.isEmpty()) {
            item { EmptyState(Icons.Rounded.Download, "No downloads yet", "Downloaded songs play with no connection.") }
        } else {
            item {
                TextButton(onClick = { confirmDeleteAll = true }, modifier = Modifier.padding(horizontal = 12.dp)) {
                    Icon(Icons.Rounded.Delete, null, tint = AppColors.Secondary)
                    Spacer(Modifier.width(6.dp))
                    Text("Remove all downloads", color = AppColors.Secondary)
                }
            }
        }
        itemsIndexed(downloaded, key = { _, t -> t.id }) { i, t ->
            TrackRow(t, onClick = { AppGraph.playback.play(downloaded, i) }, onRemove = { AppGraph.downloads.delete(t) }, removeLabel = "Remove download")
        }
    }
    if (confirmDeleteAll) {
        AlertDialog(
            onDismissRequest = { confirmDeleteAll = false },
            title = { Text("Remove all downloads?") },
            text = { Text("This deletes ${downloaded.size} songs from this phone. You can download them again later.") },
            confirmButton = {
                TextButton(onClick = { AppGraph.downloads.deleteAll(); confirmDeleteAll = false }) { Text("Remove", color = AppColors.Accent) }
            },
            dismissButton = { TextButton(onClick = { confirmDeleteAll = false }) { Text("Cancel") } },
        )
    }
}

@Composable
fun PlaylistScreen(id: String) {
    val nav = LocalNav.current
    val playlists by AppGraph.library.playlists.collectAsState()
    val playlist = playlists.firstOrNull { it.id == id }
    var confirmDelete by remember { mutableStateOf(false) }
    if (playlist == null) {
        EmptyState(Icons.AutoMirrored.Rounded.QueueMusic, "Playlist not found", "")
        return
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
        item {
            DetailHeader(playlist.name, "${playlist.tracks.size} songs", playlist.tracks.firstOrNull()?.let { artworkModel(it, large = true) }, tracks = playlist.tracks)
        }
        item {
            TextButton(onClick = { confirmDelete = true }, modifier = Modifier.padding(horizontal = 12.dp)) {
                Icon(Icons.Rounded.Delete, null, tint = AppColors.Secondary)
                Spacer(Modifier.width(6.dp))
                Text("Delete playlist", color = AppColors.Secondary)
            }
        }
        if (playlist.tracks.isEmpty()) {
            item { EmptyState(Icons.AutoMirrored.Rounded.QueueMusic, "Empty playlist", "Add songs from any song's ⋮ menu.") }
        }
        itemsIndexed(playlist.tracks, key = { _, t -> t.id }) { i, t ->
            TrackRow(
                t,
                onClick = { AppGraph.playback.play(playlist.tracks, i) },
                onRemove = { AppGraph.library.removeFromPlaylist(playlist.id, t.id) },
                removeLabel = "Remove from playlist",
            )
        }
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete \"${playlist.name}\"?") },
            text = { Text("The songs stay in your library and downloads.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    AppGraph.library.deletePlaylist(playlist.id)
                    nav.popBackStack()
                }) { Text("Delete", color = AppColors.Accent) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
}

@Composable
fun EqualizerScreen() {
    val nav = LocalNav.current
    val eq = AppGraph.playback.equalizer
    val gains by eq.gains.collectAsState()
    val enabled by eq.enabled.collectAsState()
    val preset = EqualizerController.Preset.entries.firstOrNull { it.gains == gains }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(4.dp)) {
            IconButton(onClick = { nav.popBackStack() }) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = Color.White) }
            Text("Equalizer", style = MaterialTheme.typography.headlineMedium, color = Color.White, modifier = Modifier.weight(1f))
            Switch(
                checked = enabled,
                onCheckedChange = { eq.setEnabled(it) },
                colors = SwitchDefaults.colors(checkedTrackColor = AppColors.Accent),
                modifier = Modifier.padding(end = 16.dp),
            )
        }
        if (!eq.isAvailable) {
            Text(
                "This phone doesn't offer a system equalizer, so EQ settings have no effect here.",
                color = AppColors.Secondary,
                modifier = Modifier.padding(horizontal = 20.dp),
            )
        }
        Row(
            Modifier
                .padding(horizontal = 20.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            androidx.compose.foundation.lazy.LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(EqualizerController.Preset.entries) { p ->
                    androidx.compose.material3.FilterChip(
                        selected = p == preset,
                        onClick = { eq.applyPreset(p) },
                        label = { Text(p.label) },
                        colors = androidx.compose.material3.FilterChipDefaults.filterChipColors(
                            selectedContainerColor = AppColors.Accent,
                            selectedLabelColor = Color.White,
                        ),
                    )
                }
            }
        }
        Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            EqualizerController.frequencies.forEachIndexed { band, hz ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        EqualizerController.label(hz) + " Hz",
                        color = AppColors.Secondary,
                        fontSize = 13.sp,
                        modifier = Modifier.width(64.dp),
                    )
                    Slider(
                        value = gains[band],
                        onValueChange = { eq.setGain(band, it) },
                        valueRange = -EqualizerController.MAX_DB..EqualizerController.MAX_DB,
                        enabled = enabled,
                        colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = AppColors.Accent),
                        modifier = Modifier.weight(1f),
                    )
                    Text(
                        "%+.1f dB".format(gains[band]),
                        color = Color.White,
                        fontSize = 13.sp,
                        modifier = Modifier.width(64.dp).padding(start = 8.dp),
                    )
                }
            }
        }
        Spacer(Modifier.height(16.dp))
        TextButton(onClick = { eq.applyPreset(EqualizerController.Preset.FLAT) }, modifier = Modifier.padding(horizontal = 12.dp)) {
            Text("Reset to flat", color = AppColors.Accent)
        }
    }
}

@Composable
fun showSpotifyImportSheet() {
    SpotifyImportScreen(
        onDismiss = {},
        onImportCompleted = { name, matched, unmatched in
            // TODO: Show completion summary
            // Could show a toast or navigate back
        },
        onImportCancelled = {},
    )
}

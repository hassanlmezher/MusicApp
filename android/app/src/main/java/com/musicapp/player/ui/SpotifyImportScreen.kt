package com.musicapp.player.ui

import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.PhotoLibrary
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.musicapp.player.AppGraph
import com.musicapp.player.data.DeezerApi
import com.musicapp.player.data.SpotifyImport
import com.musicapp.player.data.SpotifyMatcher
import com.musicapp.player.data.SpotifyPlaylist
import com.musicapp.player.data.SpotifyTrack
import com.musicapp.player.data.Track
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll

private const val EMBED_LIMIT = 100

@Composable
fun SpotifyImportScreen(
    onDismiss: () -> Unit,
    onImportCompleted: (playlistId: String, matchedTracks: Int, unmatchedCount: Int) -> Unit,
    onImportCancelled: () -> Unit,
) {
    var link by remember { mutableStateOf("") }
    var playlistName by remember { mutableStateOf("") }
    var downloadOffline by remember { mutableStateOf(true) }
    var importProgress by remember { mutableStateOf(0) }
    var importTotal by remember { mutableStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var isImporting by remember { mutableStateOf(false) }
    var isFetching by remember { mutableStateOf(false) }

    var fetchedPlaylist by remember { mutableStateOf<SpotifyPlaylist?>(null) }
    var summary by remember { mutableStateOf<PlaylistSummary?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current

    // iOS prefills the link field from the clipboard when it contains a Spotify link.
    LaunchedEffect(context) {
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        val text = clipboard?.primaryClip?.getItemAt(0)?.text?.toString()
        if (!text.isNullOrBlank() && SpotifyImport.parseSpotifyPlaylistId(text) != null) {
            link = text.trim()
        }
    }

    if (summary != null) {
        SpotifyImportDoneView(
            summary = summary!!,
            onImportAnother = {
                summary = null
                fetchedPlaylist = null
                link = ""
                playlistName = ""
                downloadOffline = true
                error = null
            },
            onDismiss = onDismiss,
        )
        return
    }

    if (isImporting) {
        SpotifyImportProgressView(
            progress = importProgress,
            total = importTotal,
            onCancel = {
                isImporting = false
                onImportCancelled()
            },
        )
        return
    }

    if (fetchedPlaylist != null) {
        SpotifyImportPreviewView(
            playlist = fetchedPlaylist!!,
            playlistName = playlistName,
            onPlaylistNameChange = { playlistName = it },
            downloadOffline = downloadOffline,
            onDownloadOfflineChange = { downloadOffline = it },
            onImport = { doDownload ->
                isImporting = true
                scope.launch {
                    val tracks = fetchedPlaylist!!.tracks
                    importTotal = tracks.size
                    importProgress = 0
                    val resolvedTracks = mutableListOf<Track>()

                    // Match all tracks at once (iOS uses 4-way concurrency; this app matches in parallel).
                    val results = withContext(Dispatchers.IO) {
                        tracks.map { track ->
                            async(Dispatchers.IO) {
                                SpotifyMatcher.match(track) { q -> DeezerApi.searchTracks(q) }
                            }
                        }.awaitAll()
                    }

                    for (matched in results) {
                        if (matched != null && !resolvedTracks.any { it.id == matched.id }) {
                            resolvedTracks.add(matched)
                            if (doDownload) runCatching { AppGraph.downloads.download(matched) }
                        }
                        importProgress++
                    }

                    val name = playlistName.ifBlank { fetchedPlaylist!!.name }
                    val p = withContext(Dispatchers.IO) {
                        AppGraph.library.createPlaylist(name, resolvedTracks)
                    }
                    withContext(Dispatchers.Main) {
                        isImporting = false
                        summary = PlaylistSummary(p.id, p.name, resolvedTracks.size, tracks.size)
                    }
                }
            },
            onCancel = {
                fetchedPlaylist = null
                link = ""
            },
        )
        return
    }

    Column(Modifier.padding(20.dp)) {
        Text("Import from Spotify", style = MaterialTheme.typography.titleLarge, color = Color.White)
        Spacer(Modifier.height(16.dp))

        OutlinedTextField(
            value = link,
            onValueChange = { link = it; error = null },
            label = { Text("Spotify Playlist Link") },
            placeholder = { Text("Paste playlist URL or URI...") },
            modifier = Modifier.fillMaxWidth(),
            singleLine = true,
            isError = error != null,
            leadingIcon = { Icon(Icons.Rounded.Link, null, tint = AppColors.Secondary) },
            trailingIcon = {
                if (link.isNotBlank()) {
                    IconButton(onClick = {
                        isFetching = true
                        error = null
                        scope.launch {
                            val playlist = SpotifyImport.fetchPlaylistFromEmbed(link)
                            isFetching = false
                            if (playlist != null) {
                                fetchedPlaylist = playlist
                                playlistName = playlist.name
                            } else {
                                error = "Could not fetch playlist. Check the link and try again."
                            }
                        }
                    }) {
                        if (isFetching) {
                            CircularProgressIndicator(Modifier.size(20.dp), color = AppColors.Accent, strokeWidth = 2.dp)
                        } else {
                            Icon(Icons.AutoMirrored.Rounded.ArrowForward, "Fetch", tint = Color.White)
                        }
                    }
                }
            }
        )

        if (error != null) {
            Text(error!!, color = Color.Red, fontSize = 13.sp, modifier = Modifier.padding(top = 6.dp))
        }

        Spacer(Modifier.height(16.dp))

        Button(
            onClick = {
                if (link.isNotBlank()) {
                    isFetching = true
                    error = null
                    scope.launch {
                        val playlist = SpotifyImport.fetchPlaylistFromEmbed(link)
                        isFetching = false
                        if (playlist != null) {
                            fetchedPlaylist = playlist
                            playlistName = playlist.name
                        } else {
                            error = "Could not fetch playlist. Check the link and try again."
                        }
                    }
                }
            },
            modifier = Modifier.fillMaxWidth(),
            enabled = link.isNotBlank() && !isFetching,
        ) {
            if (isFetching) {
                CircularProgressIndicator(Modifier.size(20.dp), color = Color.White, strokeWidth = 2.dp)
                Spacer(Modifier.width(8.dp))
            }
            Text("Find Playlist")
        }

        Spacer(Modifier.height(8.dp))
        OutlinedButton(onClick = onDismiss, modifier = Modifier.fillMaxWidth()) {
            Text("Cancel", color = Color.White)
        }
    }
}

private data class PlaylistSummary(
    val playlistId: String,
    val playlistName: String,
    val matched: Int,
    val total: Int,
)

@Composable
private fun SpotifyImportDoneView(
    summary: PlaylistSummary,
    onImportAnother: () -> Unit,
    onDismiss: () -> Unit,
) {
    Column(
        Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .padding(20.dp),
    ) {
        Spacer(Modifier.weight(1f))
        Box(
            Modifier
                .size(84.dp)
                .clip(RoundedCornerShape(40.dp))
                .background(AppColors.AccentGradient),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Rounded.Check, "Done", tint = Color.White, modifier = Modifier.size(40.dp))
        }
        Spacer(Modifier.height(20.dp))
        Text("Done", style = MaterialTheme.typography.headlineMedium, color = Color.White, fontWeight = FontWeight.Black, modifier = Modifier.align(Alignment.CenterHorizontally))
        Spacer(Modifier.height(6.dp))
        Text(
            "Added \"${summary.playlistName}\" to your library.",
            color = AppColors.Secondary,
            fontSize = 14.sp,
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
        Spacer(Modifier.height(16.dp))
        Text(
            if (summary.matched == summary.total) {
                "${summary.total} songs imported."
            } else {
                "${summary.matched} of ${summary.total} songs added. The rest weren't in the Deezer catalog."
            },
            color = Color.White,
            fontSize = 13.sp,
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
        Spacer(Modifier.weight(1f))

        Button(
            onClick = onImportAnother,
            modifier = Modifier.fillMaxWidth(),
        ) {
            Icon(Icons.Rounded.SwapHoriz, null)
            Spacer(Modifier.width(8.dp))
            Text("Import Another Playlist")
        }
        Spacer(Modifier.height(8.dp))
        OutlinedButton(onClick = onDismiss, modifier = Modifier.fillMaxWidth()) {
            Text("Done", color = Color.White)
        }
    }
}

@Composable
private fun SpotifyImportPreviewView(
    playlist: SpotifyPlaylist,
    playlistName: String,
    onPlaylistNameChange: (String) -> Unit,
    downloadOffline: Boolean,
    onDownloadOfflineChange: (Boolean) -> Unit,
    onImport: (Boolean) -> Unit,
    onCancel: () -> Unit,
) {
    Column(Modifier.padding(20.dp)) {
        Text("Import Playlist", style = MaterialTheme.typography.titleLarge, color = Color.White)
        Spacer(Modifier.height(12.dp))

        OutlinedTextField(
            value = playlistName,
            onValueChange = onPlaylistNameChange,
            label = { Text("Playlist Name") },
            modifier = Modifier.fillMaxWidth(),
            singleLine = true,
        )

        Spacer(Modifier.height(8.dp))
        Text(
            "by ${playlist.owner ?: "Spotify"} · ${playlist.tracks.size} songs" + if (playlist.mayBeTruncated) " (first $EMBED_LIMIT)" else "",
            color = AppColors.Secondary,
            fontSize = 13.sp,
        )

        if (!playlist.notice.isNullOrBlank()) {
            Text(playlist.notice!!, color = Color.Yellow, fontSize = 12.sp, modifier = Modifier.padding(top = 4.dp))
        }

        Spacer(Modifier.height(12.dp))
        Text("First tracks preview:", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 14.sp)
        Spacer(Modifier.height(6.dp))

        LazyColumn(Modifier.weight(1f).fillMaxWidth()) {
            items(playlist.tracks.take(10)) { track ->
                Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(track.title, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, fontSize = 14.sp)
                        Text(track.primaryArtist, color = AppColors.Secondary, maxLines = 1, overflow = TextOverflow.Ellipsis, fontSize = 12.sp)
                    }
                }
            }
        }

        Spacer(Modifier.height(12.dp))
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("Download all songs offline", color = Color.White, modifier = Modifier.weight(1f))
            Switch(checked = downloadOffline, onCheckedChange = onDownloadOfflineChange)
        }

        Spacer(Modifier.height(16.dp))
        Button(
            onClick = { onImport(downloadOffline) },
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text("Import ${playlist.tracks.size} Songs")
        }

        Spacer(Modifier.height(8.dp))
        OutlinedButton(onClick = onCancel, modifier = Modifier.fillMaxWidth()) {
            Text("Back", color = Color.White)
        }
    }
}

@Composable
private fun SpotifyImportProgressView(
    progress: Int,
    total: Int,
    onCancel: () -> Unit,
) {
    Column(
        Modifier.padding(32.dp).fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        CircularProgressIndicator(Modifier.size(64.dp), color = AppColors.Accent, strokeWidth = 6.dp)
        Spacer(Modifier.height(24.dp))
        Text("Importing songs...", color = Color.White, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(8.dp))
        Text("$progress of $total matched & imported", color = AppColors.Secondary, fontSize = 14.sp)

        val pct = if (total > 0) (progress * 100) / total else 0
        Text("$pct%", color = AppColors.Accent, fontSize = 16.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 4.dp))

        Spacer(Modifier.height(32.dp))
        OutlinedButton(onClick = onCancel) {
            Text("Cancel", color = Color.White)
        }
    }
}
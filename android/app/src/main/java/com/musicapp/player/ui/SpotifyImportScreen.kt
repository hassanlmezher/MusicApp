@Composable
fun SpotifyImportScreen(
    onDismiss: () -> Unit,
    onImportCompleted: (playlistName: String, matchedTracks: Int, unmatchedCount: Int) -> Unit,
    onImportCancelled: () -> Unit,
) {
    var link by remember { mutableStateOf("") }
    var playlistName by remember { mutableStateOf("") }
    var downloadOffline by remember { mutableStateOf(true) }
    var importProgress by remember { mutableStateOf(0) }
    var importTotal by remember { mutableStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var isImporting by remember { mutableStateOf(false) }

    // Fetch playlist when link changes or button pressed
    val fetchedPlaylist by remember { mutableStateOf<SpotifyPlaylist?>(null) }
    val matchedTracks by remember { mutableStateOf(0) }

    if (isImporting) {
        SpotifyImportProgress(
            progress = importProgress,
            total = importTotal,
            onCancel = { isImporting.value = false; onImportCancelled() },
        )
        return
    }

    if (fetchedPlaylist != null) {
        // Show preview section
        SpotifyImportPreview(
            playlist = fetchedPlaylist,
            playlistName = { playlistName = it },
            downloadOffline = { downloadOffline = it },
            onImport = { importTracks(fetchedPlaylist, downloadOffline, it) },
            onCancel = { fetchedPlaylist = null; link = "" },
            matchedTracks = matchedTracks,
        )
        return
    }

    SpotifyImportForm(
        link = { link = it },
        onFetch = {
            if (it.contains("spotify") || it.contains("SPOTIFY")) {
                isImporting.value = true
                fetchedPlaylist = SpotifyImport.fetchPlaylistFromEmbed(it)
                if (fetchedPlaylist == null) {
                    error = "Could not fetch playlist. Is the link valid?"
                    isImporting.value = false
                }
            } else {
                error = "Not a Spotify link. Please paste a Spotify playlist URL."
            }
        },
        onClearError = { error = null },
    )
}

@Composable
private fun SpotifyImportForm(
    link: (String) -> Unit,
    onFetch: () -> Unit,
    onClearError: () -> Unit,
) {
    OutlinedTextField(
        value = link,
        onValueChange = link,
        label = { Text("Spotify Playlist Link") },
        placeholder = { Text("Paste a Spotify playlist URL...") },
        modifier = Modifier.fillMaxWidth(),
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.URL),
        border = { OutlinedTextFieldDefaults.outlinedTextField(
            filled = false,
            strokeColor = if (error != null) Color.Red else MaterialTheme.colorScheme.secondary
        ) },
        trailingIcon = {
            if (link.isNotEmpty()) {
                IconButton(onClick = onFetch) {
                    Icon(Icons.Rounded.ArrowForward, "Fetch playlist")
                }
            } else {
                Box(Modifier.size(24.dp))
            }
        },
        leadingIcon = {
            Icon(Icons.Rounded.Link, "Spotify link", tint = MaterialTheme.colorScheme.primary)
        }
    )

    if (error != null) {
        Text(error, color = Color.Red, modifier = Modifier.padding(top = 4.dp))
    }

    Button(onClick = onFetch, modifier = Modifier.fillMaxWidth().padding(top = 8.dp)) {
        Text("Find Playlist", modifier = Modifier.align(Alignment.CenterRight))
    }
}

@Composable
private fun SpotifyImportPreview(
    playlist: SpotifyPlaylist,
    playlistName: (String) -> Unit,
    downloadOffline: (Boolean) -> Unit,
    onImport: (Boolean) -> Unit,
    onCancel: () -> Unit,
    matchedTracks: Int,
) {
    // Playlist header
    OutlinedTextField(
        value = playlistName,
        onValueChange = playlistName,
        label = { Text("Playlist Name") },
        modifier = Modifier.fillMaxWidth(),
        singleLine = true,
    )

    // Playlist info
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        Text("by ${playlist.owner ?: "Unknown"}", color = AppColors.Secondary, fontSize = 13.sp)
        if (playlist.mayBeTruncated) {
            Text("⚠️ Playlist may be truncated (first 100 tracks shown)", color = Color.Orange, fontSize = 12.sp)
        }
        Text("${playlist.tracks.size} tracks${if (playlist.mayBeTruncated) " (showing first 100)" else ""}", color = AppColors.Secondary, fontSize = 12.sp)
    }

    // First 5 tracks preview
    if (playlist.tracks.size >= 5) {
        Text("First 5 tracks:", style = MaterialTheme.typography.subtitle1, modifier = Modifier.padding(top = 4.dp))
        items(playlist.tracks.take(5), key = { it.id }) { track ->
            HStack {
                Text(track.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.body2)
                Spacer(Modifier.width(4.dp))
                Text(track.primaryArtist, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.body2Small)
            }
        }
    }

    // Download toggle
    HStack {
        Text("Download offline", color = AppColors.Secondary, fontSize = 13.sp)
        Switch(
            checked = downloadOffline,
            onCheckedChange = downloadOffline,
        )
    }

    // Import button
    Button(onClick = { onImport(downloadOffline) }, modifier = Modifier.fillMaxWidth().padding(top = 12.dp)) {
        Text(
            "Import ${playlist.tracks.size} Songs",
            modifier = Modifier.align(Alignment.CenterRight),
        )
    }

    // Cancel button
    OutlinedButton(
        onClick = onCancel,
        modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
    ) {
        Text("Cancel")
    }
}

@Composable
private fun SpotifyImportProgress(
    progress: Int,
    total: Int,
    onCancel: () -> Unit,
) {
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        Text("Importing $progress/$total songs", color = MaterialTheme.colorScheme.onSurface, fontSize = 14.sp)
        val pct = if (total > 0) progress * 100 / total else 0
        Text("$pct% complete", color = AppColors.Secondary, fontSize = 12.sp)
        if (onCancel != null) {
            OutlinedButton(onClick = onCancel) { Text("Stop") }
        }
    }
}
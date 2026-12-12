package com.musicapp.player.data

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap

/**
 * Unlimited offline downloads. Each song gets its full audio (`audio.m4a`), high-res cover
 * (`cover.jpg`) and synced lyrics (`lyrics.lrc`) in app-private storage. `track.json` is
 * written last, so a song only counts as downloaded once everything is in place.
 */
class DownloadManager(private val scope: CoroutineScope) {

    sealed interface State {
        data object Idle : State
        data object Queued : State
        data class Downloading(val progress: Float) : State
        data object Downloaded : State
        data class Failed(val message: String) : State
    }

    private val _states = MutableStateFlow<Map<String, State>>(emptyMap())
    private val _downloaded = MutableStateFlow<List<Track>>(emptyList())
    val states: StateFlow<Map<String, State>> = _states.asStateFlow()
    val downloaded: StateFlow<List<Track>> = _downloaded.asStateFlow()

    private val queue = Channel<Track>(Channel.UNLIMITED)
    private val cancelled = ConcurrentHashMap.newKeySet<String>()

    init {
        scope.launch(Dispatchers.IO) { refresh() }
        repeat(2) {
            scope.launch(Dispatchers.IO) { for (track in queue) process(track) }
        }
    }

    fun state(trackId: String): State = _states.value[trackId] ?: State.Idle

    fun isDownloaded(trackId: String): Boolean = LocalStore.isDownloaded(trackId)

    fun download(tracks: List<Track>) = tracks.forEach(::download)

    fun download(track: Track) {
        if (isDownloaded(track.id)) return
        val s = state(track.id)
        if (s is State.Queued || s is State.Downloading) return
        cancelled.remove(track.id)
        setState(track.id, State.Queued)
        queue.trySend(track)
    }

    fun toggle(track: Track) {
        when (state(track.id)) {
            is State.Queued, is State.Downloading -> cancel(track)
            else -> if (isDownloaded(track.id)) delete(track) else download(track)
        }
    }

    fun cancel(track: Track) {
        cancelled.add(track.id)
        setState(track.id, State.Idle)
    }

    fun delete(track: Track) {
        LocalStore.delete(track.id)
        setState(track.id, State.Idle)
        _downloaded.update { list -> list.filterNot { it.id == track.id } }
    }

    fun deleteAll() {
        _downloaded.value.forEach { LocalStore.delete(it.id) }
        _states.value = emptyMap()
        _downloaded.value = emptyList()
    }

    private fun refresh() {
        val tracks = LocalStore.downloadedTracks()
        _downloaded.value = tracks
        _states.update { map -> map + tracks.associate { it.id to State.Downloaded } }
    }

    private fun setState(id: String, state: State) {
        _states.update { it + (id to state) }
    }

    private suspend fun process(track: Track) {
        if (cancelled.remove(track.id)) return
        val folder = LocalStore.folder(track.id).apply { mkdirs() }
        val part = File(folder, "audio.part")
        try {
            setState(track.id, State.Downloading(0f))
            val stream = StreamResolver.resolve(track)
            downloadChunked(stream.streamUrl, part) { p ->
                if (track.id in cancelled) throw CancelledException()
                setState(track.id, State.Downloading(p * 0.92f))
            }

            // High-res cover: iTunes first, Deezer's XL cover as fallback.
            val coverUrl = ArtworkService.bestArtworkUrl(track) ?: track.artworkUrl ?: track.artworkSmallUrl
            if (coverUrl != null) {
                runCatching { LocalStore.artworkFile(track.id).writeBytes(Http.getBytes(coverUrl)) }
            }
            setState(track.id, State.Downloading(0.96f))
            LyricsService.rawLrc(track)?.let { lrc -> runCatching { LocalStore.lyricsFile(track.id).writeText(lrc) } }

            if (track.id in cancelled) throw CancelledException()
            val audio = LocalStore.audioFile(track.id)
            audio.delete()
            if (!part.renameTo(audio)) throw IOException("Couldn't save the audio file")
            LocalStore.metadataFile(track.id).writeText(Http.json.encodeToString(track))

            setState(track.id, State.Downloaded)
            _downloaded.update { list -> listOf(track) + list.filterNot { it.id == track.id } }
        } catch (e: CancelledException) {
            folder.deleteRecursively()
            cancelled.remove(track.id)
            setState(track.id, State.Idle)
        } catch (e: Exception) {
            part.delete()
            if (!LocalStore.isDownloaded(track.id)) folder.deleteRecursively()
            StreamResolver.forget(track)
            setState(track.id, State.Failed(e.message ?: "Download failed"))
        }
    }

    private class CancelledException : IOException("cancelled")

    /**
     * Downloads in 1 MB ranges: googlevideo throttles single long requests, ranged ones run
     * at full speed.
     */
    private suspend fun downloadChunked(url: String, target: File, progress: (Float) -> Unit) =
        withContext(Dispatchers.IO) {
            val chunk = 1L shl 20
            var offset = 0L
            var total = -1L
            FileOutputStream(target).use { out ->
                while (total < 0 || offset < total) {
                    val end = offset + chunk - 1
                    val request = Request.Builder()
                        .url(url)
                        .header("User-Agent", Http.USER_AGENT)
                        .header("Range", "bytes=$offset-$end")
                        .build()
                    Http.client.newCall(request).execute().use { response ->
                        if (!response.isSuccessful) throw IOException("HTTP ${response.code}")
                        val body = response.body ?: throw IOException("Empty response")
                        if (total < 0) {
                            total = response.header("Content-Range")?.substringAfterLast('/')?.toLongOrNull()
                                ?: body.contentLength().takeIf { response.code == 200 }
                                ?: -1L
                        }
                        val bytes = body.bytes()
                        out.write(bytes)
                        offset += bytes.size
                        if (response.code == 200) total = offset // server ignored the range: whole file sent
                        if (bytes.isEmpty()) {
                            if (total < 0) total = offset else throw IOException("Download stalled")
                        }
                    }
                    if (total > 0) progress((offset.toFloat() / total).coerceIn(0f, 1f))
                }
            }
            if (offset == 0L) throw IOException("Empty audio file")
        }
}

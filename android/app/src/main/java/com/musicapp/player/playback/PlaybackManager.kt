package com.musicapp.player.playback

import android.app.Application
import android.content.ComponentName
import android.content.Context
import android.media.AudioManager
import android.net.Uri
import androidx.core.content.ContextCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.musicapp.player.data.Http
import com.musicapp.player.data.LibraryRepository
import com.musicapp.player.data.LocalStore
import com.musicapp.player.data.RepeatMode
import com.musicapp.player.data.StreamResolver
import com.musicapp.player.data.Track
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap

/**
 * Owns the single [ExoPlayer]. Songs that are downloaded play from disk; others carry a
 * `musicapp://track/<id>` URI that is resolved to a YouTube audio stream (NewPipeExtractor) only
 * when ExoPlayer starts loading that item. [PlaybackService] wraps the same player in a
 * MediaSession for background playback, the notification and lock-screen controls.
 */
class PlaybackManager(private val app: Application, private val library: LibraryRepository) {

    private val registry = ConcurrentHashMap<String, Track>()

    val audioSessionId: Int =
        (app.getSystemService(Context.AUDIO_SERVICE) as AudioManager).generateAudioSessionId()

    private val dataSourceFactory = ResolvingDataSource.Factory(
        DefaultDataSource.Factory(
            app,
            DefaultHttpDataSource.Factory()
                .setUserAgent(Http.USER_AGENT)
                .setAllowCrossProtocolRedirects(true)
                .setConnectTimeoutMs(15_000)
                .setReadTimeoutMs(30_000),
        ),
    ) { spec -> resolve(spec) }

    private fun resolve(spec: DataSpec): DataSpec {
        if (spec.uri.scheme != SCHEME) return spec
        val id = spec.uri.lastPathSegment ?: throw IOException("Bad track URI")
        if (LocalStore.isDownloaded(id)) return spec.withUri(Uri.fromFile(LocalStore.audioFile(id)))
        val track = registry[id] ?: throw IOException("Unknown track $id")
        return spec.withUri(Uri.parse(StreamResolver.resolveBlocking(track).streamUrl))
    }

    val player: ExoPlayer = ExoPlayer.Builder(app)
        .setMediaSourceFactory(DefaultMediaSourceFactory(dataSourceFactory))
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                .build(),
            true,
        )
        .setHandleAudioBecomingNoisy(true)
        .setWakeMode(C.WAKE_MODE_NETWORK)
        .build()
        .also { it.setAudioSessionId(audioSessionId) }

    val equalizer = EqualizerController(app, audioSessionId)

    private val _current = MutableStateFlow<Track?>(null)
    private val _isPlaying = MutableStateFlow(false)
    private val _isLoading = MutableStateFlow(false)
    private val _queue = MutableStateFlow<List<Track>>(emptyList())
    private val _shuffle = MutableStateFlow(false)
    private val _repeat = MutableStateFlow(RepeatMode.OFF)
    private val _error = MutableStateFlow<String?>(null)

    val current: StateFlow<Track?> = _current.asStateFlow()
    val isPlaying: StateFlow<Boolean> = _isPlaying.asStateFlow()
    val isLoading: StateFlow<Boolean> = _isLoading.asStateFlow()
    val queue: StateFlow<List<Track>> = _queue.asStateFlow()
    val shuffle: StateFlow<Boolean> = _shuffle.asStateFlow()
    val repeat: StateFlow<RepeatMode> = _repeat.asStateFlow()
    val error: StateFlow<String?> = _error.asStateFlow()

    private var controllerFuture: ListenableFuture<MediaController>? = null

    init {
        player.addListener(object : Player.Listener {
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                val track = mediaItem?.mediaId?.let { registry[it] }
                _current.value = track
                // Counts every song start (new queue, next song, repeat) for recommendations.
                if (track != null) library.markPlayed(track)
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                _isPlaying.value = isPlaying
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                _isLoading.value = playbackState == Player.STATE_BUFFERING
            }

            override fun onPlayerError(error: PlaybackException) {
                val track = _current.value
                if (track != null) StreamResolver.forget(track)
                _error.value = "Couldn't play ${track?.title ?: "this song"}: " +
                    (error.cause?.message ?: error.message ?: "playback error")
                // Skip to the next song rather than stopping the whole queue.
                if (player.hasNextMediaItem()) {
                    player.seekToNextMediaItem()
                    player.prepare()
                    player.play()
                }
            }
        })
    }

    // region Commands

    fun play(tracks: List<Track>, startAt: Int = 0) {
        if (tracks.isEmpty()) return
        ensureService()
        tracks.forEach { registry[it.id] = it }
        _queue.value = tracks
        _error.value = null
        player.setMediaItems(tracks.map(::mediaItem), startAt.coerceIn(0, tracks.lastIndex), 0L)
        player.prepare()
        player.play()
    }

    fun playNext(track: Track) {
        if (player.mediaItemCount == 0) return play(listOf(track))
        registry[track.id] = track
        player.addMediaItem(player.currentMediaItemIndex + 1, mediaItem(track))
        syncQueue()
    }

    fun addToQueue(track: Track) {
        if (player.mediaItemCount == 0) return play(listOf(track))
        registry[track.id] = track
        player.addMediaItem(mediaItem(track))
        syncQueue()
    }

    fun togglePlayPause() {
        if (player.isPlaying) player.pause() else {
            if (player.playbackState == Player.STATE_IDLE) player.prepare()
            if (player.playbackState == Player.STATE_ENDED) player.seekTo(0, 0L)
            player.play()
        }
    }

    fun next() {
        if (player.hasNextMediaItem()) player.seekToNextMediaItem()
    }

    fun previous() {
        if (player.currentPosition > 3000 || !player.hasPreviousMediaItem()) player.seekTo(0L)
        else player.seekToPreviousMediaItem()
    }

    fun seekTo(positionMs: Long) = player.seekTo(positionMs)

    fun skipTo(index: Int) {
        if (index in 0 until player.mediaItemCount) {
            player.seekTo(index, 0L)
            player.play()
        }
    }

    fun toggleShuffle() {
        player.shuffleModeEnabled = !player.shuffleModeEnabled
        _shuffle.value = player.shuffleModeEnabled
    }

    fun cycleRepeat() {
        val next = when (_repeat.value) {
            RepeatMode.OFF -> RepeatMode.ALL
            RepeatMode.ALL -> RepeatMode.ONE
            RepeatMode.ONE -> RepeatMode.OFF
        }
        player.repeatMode = when (next) {
            RepeatMode.OFF -> Player.REPEAT_MODE_OFF
            RepeatMode.ALL -> Player.REPEAT_MODE_ALL
            RepeatMode.ONE -> Player.REPEAT_MODE_ONE
        }
        _repeat.value = next
    }

    fun clearError() {
        _error.value = null
    }

    val positionMs: Long get() = player.currentPosition.coerceAtLeast(0L)

    val durationMs: Long
        get() {
            val d = player.duration
            return if (d != C.TIME_UNSET && d > 0) d else ((_current.value?.duration ?: 0.0) * 1000).toLong()
        }

    // endregion

    private fun syncQueue() {
        _queue.value = (0 until player.mediaItemCount).mapNotNull { registry[player.getMediaItemAt(it).mediaId] }
    }

    private fun mediaItem(track: Track): MediaItem {
        val uri = if (LocalStore.isDownloaded(track.id)) Uri.fromFile(LocalStore.audioFile(track.id))
        else Uri.parse("$SCHEME://track/${Uri.encode(track.id)}")
        // Local cover first, so the notification artwork works offline.
        val art = LocalStore.localArtwork(track.id)?.let { Uri.fromFile(it) }
            ?: (track.artworkUrl ?: track.artworkSmallUrl)?.let { Uri.parse(it) }
        return MediaItem.Builder()
            .setMediaId(track.id)
            .setUri(uri)
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(track.title)
                    .setArtist(track.artist)
                    .setAlbumTitle(track.album)
                    .setArtworkUri(art)
                    .build(),
            )
            .build()
    }

    /** Binds [PlaybackService] so playback keeps going in the background with a notification. */
    private fun ensureService() {
        if (controllerFuture != null) return
        val token = SessionToken(app, ComponentName(app, PlaybackService::class.java))
        controllerFuture = MediaController.Builder(app, token).buildAsync().also { future ->
            future.addListener({}, ContextCompat.getMainExecutor(app))
        }
    }

    companion object {
        const val SCHEME = "musicapp"
    }
}

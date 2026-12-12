package com.musicapp.player.data

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.services.youtube.linkHandler.YoutubeSearchQueryHandlerFactory
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs
import kotlin.math.min

/**
 * Matches catalog metadata (title + artist + duration) to a YouTube upload and extracts its
 * best audio-only M4A stream on-device with NewPipeExtractor. Same scoring as the iOS app.
 */
object StreamResolver {
    data class Resolved(val videoUrl: String, val streamUrl: String, val bitrate: Int, val isM4a: Boolean)

    class NoMatchException : IOException("Couldn't find a matching audio source for this song.")
    class NoAudioException : IOException("No playable audio stream was found.")

    private data class Candidate(val url: String, val title: String, val channel: String, val duration: Double?)

    private lateinit var prefs: SharedPreferences
    private val streamCache = ConcurrentHashMap<String, Pair<Resolved, Long>>()

    fun init(context: Context) {
        prefs = context.getSharedPreferences("resolver", Context.MODE_PRIVATE)
    }

    /** Blocking variant for ExoPlayer's loader thread. */
    fun resolveBlocking(track: Track): Resolved = runBlocking { resolve(track) }

    suspend fun resolve(track: Track): Resolved = withContext(Dispatchers.IO) {
        // googlevideo URLs expire after ~6 h; reuse for 1 h.
        streamCache[track.id]?.let { (resolved, at) ->
            if (System.currentTimeMillis() - at < 3_600_000) return@withContext resolved
        }
        val hadCached = prefs.contains(key(track))
        val resolved = try {
            extract(videoUrl(track))
        } catch (e: Exception) {
            // A cached mapping may point to a removed video: search again once.
            if (!hadCached) throw e
            forget(track)
            extract(videoUrl(track))
        }
        streamCache[track.id] = resolved to System.currentTimeMillis()
        resolved
    }

    fun forget(track: Track) {
        streamCache.remove(track.id)
        prefs.edit().remove(key(track)).apply()
    }

    private fun key(track: Track) = "yt.${track.id}"

    // region Extraction

    private fun extract(videoUrl: String): Resolved {
        val info = StreamInfo.getInfo(ServiceList.YouTube, videoUrl)
        val audio: List<AudioStream> = info.audioStreams.filter {
            it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && it.isUrl && !it.content.isNullOrBlank()
        }
        fun rate(s: AudioStream) = if (s.averageBitrate > 0) s.averageBitrate else s.bitrate
        val best = audio.filter { it.format == MediaFormat.M4A }.maxByOrNull(::rate)
            ?: audio.maxByOrNull(::rate)
            ?: throw NoAudioException()
        return Resolved(videoUrl, best.content, rate(best), best.format == MediaFormat.M4A)
    }

    // endregion

    // region Matching

    private fun videoUrl(track: Track): String {
        prefs.getString(key(track), null)?.let { return it }
        val candidates = search("${track.artist} - ${track.title}")
        val best = pickBest(candidates, track) ?: throw NoMatchException()
        prefs.edit().putString(key(track), best.url).apply()
        return best.url
    }

    private fun search(query: String): List<Candidate> {
        val extractor = ServiceList.YouTube.getSearchExtractor(
            query, listOf(YoutubeSearchQueryHandlerFactory.VIDEOS), "",
        )
        extractor.fetchPage()
        val items = extractor.initialPage.items.filterIsInstance<StreamInfoItem>()
        if (items.isEmpty()) throw NoMatchException()
        return items.map {
            Candidate(
                url = it.url,
                title = it.name ?: "",
                channel = it.uploaderName ?: "",
                duration = it.duration.takeIf { d -> d > 0 }?.toDouble(),
            )
        }
    }

    private val badWords = listOf(
        "live", "cover", "karaoke", "instrumental", "remix", "slowed", "sped up", "nightcore", "8d",
        "reverb", "acoustic", "reaction", "tutorial", "lesson", "1 hour", "10 hours",
    )

    private fun pickBest(candidates: List<Candidate>, track: Track): Candidate? {
        val wantedTitle = track.title.lowercase()
        val artist = track.artist.lowercase()
        val core = LyricsService.cleanTitle(wantedTitle)

        fun score(c: Candidate, rank: Int): Double {
            val title = c.title.lowercase()
            val channel = c.channel.lowercase()
            var s = rank * 2.0 // earlier search results are usually better
            val d = c.duration
            s += if (d != null && track.duration > 0) {
                val diff = abs(d - track.duration)
                if (diff <= 3) 0.0 else min(diff, 600.0) * 1.5
            } else 30.0
            if (!title.contains(core)) s += 40
            if (channel.contains(artist) || channel.endsWith(" - topic")) s -= 15
            if (title.contains("official audio") || title.contains("audio")) s -= 8
            if (channel.endsWith(" - topic")) s -= 10
            if (title.contains("official video") || title.contains("music video")) s += 4
            for (word in badWords) if (title.contains(word) && !wantedTitle.contains(word)) s += 35
            return s
        }

        return candidates.take(12)
            .mapIndexed { i, c -> c to score(c, i) }
            .minByOrNull { it.second }?.first
    }

    // endregion
}

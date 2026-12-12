package com.musicapp.player

import android.app.Application
import com.musicapp.player.data.DownloadManager
import com.musicapp.player.data.HomeFeed
import com.musicapp.player.data.Http
import com.musicapp.player.data.LibraryRepository
import com.musicapp.player.data.LocalStore
import com.musicapp.player.data.NewPipeDownloader
import com.musicapp.player.data.StreamResolver
import com.musicapp.player.playback.PlaybackManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.schabi.newpipe.extractor.NewPipe

/** App-wide singletons, created once in [MusicApplication.onCreate]. */
object AppGraph {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    lateinit var library: LibraryRepository
        private set
    lateinit var downloads: DownloadManager
        private set
    lateinit var playback: PlaybackManager
        private set
    lateinit var home: HomeFeed
        private set

    fun init(app: Application) {
        NewPipe.init(NewPipeDownloader(Http.client))
        LocalStore.init(app)
        StreamResolver.init(app)
        library = LibraryRepository(app, scope)
        downloads = DownloadManager(scope)
        playback = PlaybackManager(app, library)
        home = HomeFeed(library, downloads)
    }
}

class MusicApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        AppGraph.init(this)
    }
}

package com.musicapp.player.ui

import android.Manifest
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.musicapp.player.AppGraph

val LocalNav = staticCompositionLocalOf<NavHostController> { error("No NavController") }
val LocalOpenPlayer = staticCompositionLocalOf<() -> Unit> { {} }

class MainActivity : ComponentActivity() {
    private val askNotifications = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (Build.VERSION.SDK_INT >= 33) askNotifications.launch(Manifest.permission.POST_NOTIFICATIONS)
        setContent { MusicAppTheme { AppRoot() } }
    }
}

private enum class Tab(val route: String, val label: String, val icon: ImageVector) {
    HOME("home", "Home", Icons.Rounded.Home),
    SEARCH("search", "Search", Icons.Rounded.Search),
    LIBRARY("library", "Library", Icons.Rounded.LibraryMusic),
}

@Composable
fun AppRoot() {
    val nav = rememberNavController()
    var showPlayer by rememberSaveable { mutableStateOf(false) }
    val current by AppGraph.playback.current.collectAsState()
    val error by AppGraph.playback.error.collectAsState()
    val snackbar = remember { SnackbarHostState() }

    LaunchedEffect(error) {
        val message = error ?: return@LaunchedEffect
        snackbar.showSnackbar(message)
        AppGraph.playback.clearError()
    }

    CompositionLocalProvider(LocalNav provides nav, LocalOpenPlayer provides { showPlayer = true }) {
        Box(Modifier.fillMaxSize()) {
            Scaffold(
                containerColor = AppColors.Background,
                snackbarHost = { SnackbarHost(snackbar) },
                bottomBar = {
                    Column {
                        if (current != null) MiniPlayer(onOpen = { showPlayer = true })
                        BottomBar(nav)
                    }
                },
            ) { padding ->
                NavHost(nav, startDestination = Tab.HOME.route, modifier = Modifier.padding(padding)) {
                    composable(Tab.HOME.route) { HomeScreen(openSearch = { nav.switchTab(Tab.SEARCH.route) }) }
                    composable(Tab.SEARCH.route) { SearchScreen() }
                    composable(Tab.LIBRARY.route) { LibraryScreen() }
                    composable("spotify-import") {
                        SpotifyImportScreen(
                            onDismiss = { nav.popBackStack() },
                            onImportCompleted = { playlistId, matched, unmatched ->
                                nav.navigate("playlist/$playlistId") {
                                    popUpTo(Tab.LIBRARY.route)
                                }
                            },
                            onImportCancelled = { nav.popBackStack() },
                        )
                    }
                    composable("liked") { LikedScreen() }
                    composable("downloads") { DownloadsScreen() }
                    composable("equalizer") { EqualizerScreen() }
                    composable(
                        "album/{id}",
                        arguments = listOf(navArgument("id") { type = NavType.LongType }),
                    ) { entry -> AlbumScreen(entry.arguments?.getLong("id") ?: 0L) }
                    composable(
                        "artist/{id}",
                        arguments = listOf(navArgument("id") { type = NavType.LongType }),
                    ) { entry -> ArtistScreen(entry.arguments?.getLong("id") ?: 0L) }
                    composable("playlist/{id}") { entry -> PlaylistScreen(entry.arguments?.getString("id") ?: "") }
                }
            }

            AnimatedVisibility(
                visible = showPlayer && current != null,
                enter = slideInVertically(tween(320)) { it } + fadeIn(tween(200)),
                exit = slideOutVertically(tween(260)) { it } + fadeOut(tween(200)),
            ) {
                BackHandler { showPlayer = false }
                NowPlayingScreen(onClose = { showPlayer = false })
            }
        }
    }
}

private fun NavHostController.switchTab(route: String) {
    navigate(route) {
        popUpTo(graph.findStartDestination().id) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

@Composable
private fun BottomBar(nav: NavHostController) {
    val entry by nav.currentBackStackEntryAsState()
    val route = entry?.destination?.route
    NavigationBar(containerColor = Color(0xF20A0A0D)) {
        Tab.entries.forEach { tab ->
            NavigationBarItem(
                selected = route == tab.route,
                onClick = { nav.switchTab(tab.route) },
                icon = { Icon(tab.icon, null) },
                label = { Text(tab.label) },
                colors = NavigationBarItemDefaults.colors(
                    selectedIconColor = Color.White,
                    selectedTextColor = Color.White,
                    indicatorColor = AppColors.Accent.copy(alpha = 0.35f),
                    unselectedIconColor = AppColors.Secondary,
                    unselectedTextColor = AppColors.Secondary,
                ),
            )
        }
    }
}

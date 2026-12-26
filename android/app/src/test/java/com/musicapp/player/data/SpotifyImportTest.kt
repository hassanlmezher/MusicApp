package com.musicapp.player.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SpotifyImportTest {
    private val id = "37i9dQZF1DXcBWIGoYBM5M"

    @Test fun parsesPlaylistLinks() {
        assertEquals(id, SpotifyImport.parseSpotifyPlaylistId("https://open.spotify.com/intl-en/playlist/$id?si=abc"))
        assertEquals(id, SpotifyImport.parseSpotifyPlaylistId("spotify:playlist:$id"))
        assertEquals(id, SpotifyImport.parseSpotifyPlaylistId(id))
        assertNull(SpotifyImport.parseSpotifyPlaylistId("https://open.spotify.com/track/$id"))
        assertNull(SpotifyImport.parseSpotifyPlaylistId("https://open.spotify.com/playlist/${id}AA"))
        assertNull(SpotifyImport.parseSpotifyPlaylistId("3A5PFpstA9HG1LmUzILLG2uL"))
        assertTrue(SpotifyImport.isSpotifyLink("https://spotify.link/short123"))
    }

    @Test fun parsesCurrentEmbedShapeAndSkipsEpisodes() {
        val html = """<script id="__NEXT_DATA__" type="application/json">
            {"props":{"pageProps":{"state":{"data":{"entity":{
              "name":"Mix","subtitle":"Owner","trackList":[
                {"entityType":"episode","uri":"spotify:episode:$id","title":"Episode"},
                {"entityType":"track","uri":"spotify:track:$id","title":"Song",
                 "subtitle":"Tyler, The Creator, Guest","duration":183000,"isExplicit":true}
              ]}}}}}}</script>"""
        val playlist = SpotifyImport.parseEmbedHtml(id, html)
        assertEquals("Mix", playlist.name)
        assertEquals("Owner", playlist.owner)
        assertEquals(1, playlist.tracks.size)
        assertEquals(listOf("Tyler, The Creator", "Guest"), playlist.tracks.single().artists)
        assertEquals(183.0, playlist.tracks.single().duration, 0.001)
        assertTrue(playlist.tracks.single().explicit)
        assertFalse(playlist.mayBeTruncated)
    }

    @Test fun rejectsWrongRecordingAndKeepsBestMatch() {
        val song = SpotifyTrack(id, "Song", listOf("Singer"), 180.0, false)
        val wrong = Track("dz-1", "Another Song", "Singer", duration = 180.0)
        val wrongDuration = Track("dz-2", "Song", "Singer", duration = 230.0)
        val right = Track("dz-3", "Song", "Singer", duration = 181.0)
        assertNull(SpotifyMatcher.score(wrong, song))
        assertNull(SpotifyMatcher.score(wrongDuration, song))
        assertEquals(right, SpotifyMatcher.best(listOf(wrong, wrongDuration, right), song))
        assertNotNull(SpotifyMatcher.score(right, song))
        assertEquals("sp-$id", SpotifyMatcher.fallback(song).id)
    }
}

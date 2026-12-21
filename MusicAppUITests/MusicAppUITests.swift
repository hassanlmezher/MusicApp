import XCTest

/// End-to-end walkthrough of every screen on an iPhone simulator.
/// Steps that depend on the network are "soft": they record a screenshot of whatever
/// state the app is in instead of failing the whole run.
@MainActor
final class MusicAppUITests: XCTestCase {
    private lazy var app = XCUIApplication()
    private var step = 0

    func testFullWalkthrough() {
        continueAfterFailure = true
        app.launchArguments += ["-uiTesting"]
        app.launch()

        // 1. Home
        _ = element("speedDial").waitForExistence(timeout: 30)
        pause(4)
        snap("home")
        app.swipeUp()
        pause(1.5)
        snap("home-charts")
        app.swipeUp()
        pause(1)
        snap("home-albums")
        app.swipeDown(); app.swipeDown(); app.swipeDown()

        // Search tab: genre grid and a genre page
        _ = tapIfExists(element("tab-Search"))
        pause(3)
        snap("search-browse-all")
        if let genre = firstHittable(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Pop'"))) {
            genre.tap()
            pause(4)
            snap("genre-detail")
            goBack()
        }

        // 2. Search songs
        let search = app.searchFields.firstMatch
        if search.waitForExistence(timeout: 10) {
            search.tap()
            search.typeText("Daft Punk")
            _ = element("trackRow").waitForExistence(timeout: 20)
            pause(1.5)
            snap("search-songs")
        }

        likeSongs(9)

        // 3. Albums scope → album detail
        if tapIfExists(element("scope-Albums")) {
            pause(4)
            snap("search-albums")
            if let album = firstHittable(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Discovery'")))
                ?? firstHittable(app.scrollViews.buttons) {
                album.tap()
                pause(5)
                snap("album-detail")
                app.swipeUp()
                pause(1)
                snap("album-tracks")
                checkLastRowClearsTabBar("album-bottom")
                goBack()
            }
        }

        // 4. Artists scope → artist detail
        if tapIfExists(element("scope-Artists")) {
            pause(4)
            snap("search-artists")
            if let artist = firstHittable(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Daft Punk'"))) {
                artist.tap()
                pause(5)
                snap("artist-detail")
                goBack()
            }
        }

        // 5. Play a song
        _ = tapIfExists(element("scope-Songs"))
        pause(3)
        let row = element("trackRow")
        if row.waitForExistence(timeout: 15) {
            row.tap()
            pause(2)
            snap("playback-starting")
            // Give on-device stream extraction time to finish.
            _ = element("miniPlayPause").waitForExistence(timeout: 90)
            pause(3)
            snap("mini-player")
        }

        // 6. Now Playing
        let mini = element("miniPlayer")
        if mini.waitForExistence(timeout: 5) {
            mini.tap()
            pause(2.5)
            snap("now-playing")

            if tapIfExists(element("lyricsButton")) {
                pause(4)
                snap("now-playing-lyrics")
                _ = tapIfExists(element("lyricsButton"))
                pause(1.5)
            }
            if tapIfExists(element("eqButton")) {
                pause(1.5)
                snap("equalizer")
                if tapIfExists(element("preset-bassBoost")) {
                    pause(1)
                    snap("equalizer-bass-boost")
                }
                _ = tapIfExists(app.buttons["Done"])
                pause(1.5)
            }
            if tapIfExists(element("queueButton")) {
                pause(1.5)
                snap("queue")
                _ = tapIfExists(app.buttons["Done"])
                pause(1.5)
            }
            if tapIfExists(element("sleepButton")) {
                pause(1.5)
                snap("sleep-timer")
                _ = tapIfExists(app.buttons["15 minutes"])
                pause(1.5)
                snap("sleep-timer-on")
            }
            if tapIfExists(element("carButton")) {
                pause(2)
                snap("car-mode")
                _ = tapIfExists(element("closeCarMode"))
                pause(1.5)
            }
            _ = tapIfExists(element("playPause"))
            pause(1.5)
            snap("now-playing-paused")
            _ = tapIfExists(element("closePlayer"))
            pause(1.5)
        }

        // Home with the Now Playing card
        _ = tapIfExists(element("tab-Home"))
        pause(2)
        snap("home-now-playing")

        // 7. Library
        _ = tapIfExists(element("tab-Library"))
        pause(2)
        snap("library")
        if tapIfExists(element("section-History")) {
            pause(1.5)
            snap("library-history")
        }
        if tapIfExists(element("section-Stats")) {
            pause(1.5)
            snap("library-stats")
        }
        _ = tapIfExists(element("section-Playlists"))
        pause(1)

        if tapIfExists(element("newPlaylist")) {
            let field = app.alerts.textFields.firstMatch
            if field.waitForExistence(timeout: 5) {
                field.typeText("Road Trip")
                _ = tapIfExists(app.alerts.buttons["Create"])
                pause(2)
                snap("library-playlist-created")
            }
        }
        app.swipeUp(); app.swipeUp()
        pause(1.5)
        snap("library-bottom")
        app.swipeDown(); app.swipeDown()
        pause(1)

        if tapIfExists(element("likedTile")) {
            pause(2)
            snap("liked-songs")
            checkLastRowClearsTabBar("liked-songs-bottom")
            goBack()
        }
        if tapIfExists(element("downloadsTile")) {
            pause(2)
            snap("downloads")
            goBack()
        }
    }

    // MARK: Helpers

    /// Likes the first search results so the Liked Songs list is longer than the screen.
    private func likeSongs(_ wanted: Int) {
        var done = Set<String>()
        app.swipeUp(velocity: .slow) // closes the keyboard, which covers the lower rows
        pause(1)
        for _ in 0..<4 where done.count < wanted {
            let rows = app.descendants(matching: .any).matching(identifier: "trackRow")
            for i in 0..<min(rows.count, 14) where done.count < wanted {
                let row = rows.element(boundBy: i)
                guard row.exists, row.frame.minY > 200, row.frame.maxY < app.frame.height - 180, row.isHittable else { continue }
                let label = row.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "|")
                guard !done.contains(label) else { continue }
                row.press(forDuration: 1.0)
                let like = app.buttons.matching(NSPredicate(format: "label ==[c] 'Like'")).firstMatch
                if like.waitForExistence(timeout: 3) { like.tap(); done.insert(label) } else {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap() // close the menu
                }
                pause(0.7)
            }
            app.swipeUp(velocity: .slow)
            pause(0.8)
        }
        print("Liked \(done.count) songs")
        for _ in 0..<4 { app.swipeDown() }
    }

    /// The end of a long list must scroll clear of the mini player / tab bar.
    private func checkLastRowClearsTabBar(_ name: String) {
        for _ in 0..<5 { app.swipeUp() }
        pause(1.5)
        snap(name)
        let rows = app.descendants(matching: .any).matching(identifier: "trackRow")
        let bottom = (0..<rows.count).map { rows.element(boundBy: $0) }.filter(\.exists).map(\.frame.maxY).max() ?? 0
        let mini = element("miniPlayer")
        let bar = mini.exists ? mini.frame.minY : element("tab-Library").frame.minY
        print("Last row bottom \(bottom), bar top \(bar), rows \(rows.count)")
        XCTAssertGreaterThan(bottom, 0)
        XCTAssertLessThanOrEqual(bottom, bar + 1, "The last row is hidden behind the bottom bar")
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func firstHittable(_ query: XCUIElementQuery) -> XCUIElement? {
        let count = min(query.count, 12)
        for i in 0..<count {
            let e = query.element(boundBy: i)
            if e.exists && e.isHittable { return e }
        }
        return nil
    }

    @discardableResult
    private func tapIfExists(_ e: XCUIElement, timeout: TimeInterval = 6) -> Bool {
        guard e.waitForExistence(timeout: timeout), e.isHittable else { return false }
        e.tap()
        return true
    }

    private func goBack() {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists && back.isHittable { back.tap() } else { app.swipeRight() }
        pause(1.2)
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func snap(_ name: String) {
        step += 1
        let label = String(format: "%02d-%@", step, name)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(label).png")
            try? shot.pngRepresentation.write(to: url)
        }
    }
}

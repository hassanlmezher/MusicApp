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

        if tapIfExists(element("likedTile")) {
            pause(2)
            snap("liked-songs")
            goBack()
        }
        if tapIfExists(element("downloadsTile")) {
            pause(2)
            snap("downloads")
            goBack()
        }
    }

    /// Long lists must scroll clear of the floating tab bar and mini player.
    func testListsClearBottomBar() throws {
        continueAfterFailure = true
        app.launchArguments += ["-uiTesting"]
        app.launch()

        // An album (scroll view)
        XCTAssertTrue(tapIfExists(element("tab-Search"), timeout: 30))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap()
        search.typeText("Daft Punk Discovery")
        XCTAssertTrue(tapIfExists(element("scope-Albums"), timeout: 15))
        pause(4)
        let album = try XCTUnwrap(firstHittable(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Discovery'"))))
        album.tap()
        XCTAssertTrue(element("trackRow").waitForExistence(timeout: 20))
        app.swipeUp()
        pause(1.5)

        // Like the visible songs, so Liked Songs (same screen as playlists) is longer than the display.
        let rows = app.descendants(matching: .any).matching(identifier: "trackRow")
        var liked = 0
        for i in 0..<rows.count where liked < 9 {
            let row = rows.element(boundBy: i)
            guard row.exists, row.frame.minY > 160, row.frame.maxY < app.frame.height - 130, row.isHittable else { continue }
            // The "•••" menu at the end of the row.
            guard let more = row.buttons.allElementsBoundByIndex.last(where: { $0.isHittable }) else { continue }
            more.tap()
            let like = app.buttons.matching(NSPredicate(format: "label ==[c] 'Like'")).firstMatch
            guard like.waitForExistence(timeout: 4) else {
                snap("like-menu-missing")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
                pause(1)
                continue
            }
            like.tap()
            liked += 1
            pause(1)
        }
        checkLastRowClearsBar("album-bottom", in: app.scrollViews.firstMatch)

        // Liked Songs (list), without and with the mini player
        XCTAssertTrue(tapIfExists(element("tab-Library")))
        pause(1.5)
        XCTAssertTrue(tapIfExists(element("likedTile")))
        pause(2)
        let list = app.collectionViews.firstMatch
        checkLastRowClearsBar("list-bottom", in: list)
        if let row = firstHittable(list.descendants(matching: .any).matching(identifier: "trackRow")) {
            row.tap()
            XCTAssertTrue(element("miniPlayer").waitForExistence(timeout: 10))
            checkLastRowClearsBar("list-bottom-mini-player", in: list)
        }
    }

    private func checkLastRowClearsBar(_ name: String, in container: XCUIElement) {
        for _ in 0..<4 { app.swipeUp() }
        pause(1.5)
        snap(name)
        let rows = container.descendants(matching: .any).matching(identifier: "trackRow")
        let bottom = (0..<rows.count).map { rows.element(boundBy: $0) }.filter(\.exists).map(\.frame.maxY).max() ?? 0
        let mini = element("miniPlayer")
        let bar = (mini.exists ? mini : element("tab-Library")).frame.minY
        XCTAssertGreaterThan(bottom, bar - 200, "\(name): list too short to prove anything")
        XCTAssertLessThanOrEqual(bottom, bar, "\(name): last row is hidden behind the bottom bar")
    }

    // MARK: Helpers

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

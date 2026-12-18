import XCTest
import Darwin

/// Device smoke coverage. Gameplay that changes farm assets belongs in an
/// isolated QA account; this suite only opens the app and restores foreground.
final class JourneyDeviceUITests: XCTestCase {
    /// JOURNEY_BUNDLE_ID (TEST_RUNNER_JOURNEY_BUNDLE_ID) picks another installed app, e.g. SEN-C-883's simulator
    /// internal package app.gensen.maps.internal.
    private let app = XCUIApplication(
        bundleIdentifier: ProcessInfo.processInfo.environment["JOURNEY_BUNDLE_ID"] ?? "app.gensen.maps")

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testColdLaunchAndForegroundRecovery() {
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        sleep(5)
        XCTAssertEqual(app.state, .runningForeground)
        capture("01-cold-launch")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(3)
        XCTAssertEqual(app.state, .runningForeground)
        capture("02-foreground-restored")
    }

    /// Run once on the fresh QA installation after reviewing the city-picker
    /// screenshot. It selects a city locally and browses the map; it never
    /// confirms farm creation, relocation, purchases, or rewards.
    func testCityMapEntryAndGestures() {
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        sleep(1)
        capture("03-before-city-selection")

        // Los Angeles button in the observed iPhone 14 Pro portrait layout.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.56)).tap()
        sleep(12)
        XCTAssertEqual(app.state, .runningForeground)
        capture("04-city-map-entry")
        XCTAssertTrue(app.buttons["About this map"].exists,
                      "The native map view did not appear after choosing a city")

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.40))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.44))
        start.press(forDuration: 0.1, thenDragTo: end)
        sleep(2)
        capture("05-map-after-drag")

        app.pinch(withScale: 1.4, velocity: 0.5)
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
        capture("06-map-after-pinch")
    }

    /// Players who already own a farm skip city selection: a cold launch must
    /// reach the native map directly without any city tap. Opens the farm tab
    /// and returns; it never plants, relocates, purchases, or claims rewards.
    func testFarmOwnerColdLaunchLandsOnMap() {
        app.terminate()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        sleep(14)
        capture("owner-01-cold-launch")
        XCTAssertTrue(app.buttons["About this map"].exists,
                      "A farm owner's cold launch did not reach the native map")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        sleep(3)
        capture("owner-02-foreground-restored")

        // Bottom tab bar Farm entry, then the farm header back button.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.945)).tap()
        sleep(10)
        capture("owner-03-farm")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.09)).tap()
        sleep(5)
        XCTAssertEqual(app.state, .runningForeground)
        capture("owner-04-back-to-map")
    }

    /// Read-only diagnostic for the user's TestFlight invitation issue.
    /// This is separate from Journey gameplay acceptance.
    func testInspectTestFlightInbox() {
        let testFlight = XCUIApplication(bundleIdentifier: "com.apple.TestFlight")
        testFlight.activate()
        XCTAssertTrue(testFlight.wait(for: .runningForeground, timeout: 15))
        sleep(4)
        capture("testflight-inbox", application: testFlight)
    }

    /// Preserve the currently displayed app state while recording the reported
    /// map failure. Do not choose a city or submit any farm action here.
    func testInspectJourneyCurrentScreen() {
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        sleep(1)
        capture("journey-current-screen")
        sleep(8)
        capture("journey-current-screen-after-wait")
    }

    /// Compare city selection immediately after launch with a delayed entry.
    /// Both cases select the already chosen city and never generate a farm.
    func testCityMapStartupTiming() {
        for delay in [0, 4] {
            app.terminate()
            app.launch()
            if delay > 0 { sleep(UInt32(delay)) }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.56)).tap()
            sleep(8)
            XCTAssertEqual(app.state, .runningForeground)
            capture("map-startup-delay-\(delay)")
        }
    }

    /// A transient bind failure must not leave the native map permanently
    /// unavailable. This test targets the separate QA app with networking
    /// redirected away from the production game service.
    func testNativeMapRecoversAfterListenerFailure() {
        let qaApp = XCUIApplication(bundleIdentifier: "app.gensen.maps.mapqa")
        app.terminate()
        qaApp.terminate()
        var blocker = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        XCTAssertGreaterThanOrEqual(blocker, 0)
        defer { if blocker >= 0 { Darwin.close(blocker) } }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(46464).bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(blocker, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0, "Cannot reserve the QA loopback port: errno \(errno)")

        qaApp.launch()
        XCTAssertTrue(qaApp.wait(for: .runningForeground, timeout: 15))
        sleep(3)
        allowQAFirstRunWiFiIfShown()
        qaApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.56)).tap()
        sleep(3)
        capture("listener-port-held", application: qaApp)
        XCTAssertFalse(qaApp.buttons["About this map"].exists)

        Darwin.close(blocker)
        blocker = -1
        let deadline = Date().addingTimeInterval(18)
        while Date() < deadline && !qaApp.buttons["About this map"].exists {
            allowQAFirstRunWiFiIfShown()
            Thread.sleep(forTimeInterval: 0.25)
        }
        allowQAFirstRunWiFiIfShown()
        sleep(3)
        capture("listener-port-released", application: qaApp)
        XCTAssertTrue(qaApp.buttons["About this map"].exists,
                      "Map did not recover after the transient listener failure")
    }

    /// Account test build (app.gensen.maps.accounts): capture the screen and accept the
    /// local-network prompt only when it names this test app. Never touches Sign in with Apple.
    func testAccountsInspectAndAllowLocalNetwork() {
        let accounts = XCUIApplication(bundleIdentifier: "app.gensen.maps.accounts")
        accounts.activate()
        XCTAssertTrue(accounts.wait(for: .runningForeground, timeout: 15))
        sleep(3)
        capture("accounts-launch", application: accounts)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        if alert.exists && alert.label.contains("Journey Acc") {
            capture("accounts-alert", application: springboard)
            for label in ["允许", "Allow"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                break
            }
        }
        sleep(8)
        capture("accounts-after-wait", application: accounts)
    }

    private func allowQAFirstRunWiFiIfShown() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let wifiOnly = springboard.buttons["仅限无线局域网"]
        if wifiOnly.exists { wifiOnly.tap() }
    }

    func testQAMapReentryForegroundAndGestures() {
        let qaApp = XCUIApplication(bundleIdentifier: "app.gensen.maps.mapqa")
        qaApp.activate()
        XCTAssertTrue(qaApp.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(qaApp.buttons["About this map"].waitForExistence(timeout: 10))
        qaApp.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.90)).tap()
        sleep(1)
        capture("qa-returned-to-city-picker", application: qaApp)
        qaApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.475)).tap()
        sleep(8)
        XCTAssertTrue(qaApp.buttons["About this map"].exists)
        capture("qa-shanghai-map", application: qaApp)

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(qaApp.wait(for: .runningBackground, timeout: 10))
        qaApp.activate()
        XCTAssertTrue(qaApp.wait(for: .runningForeground, timeout: 10))
        sleep(2)
        XCTAssertTrue(qaApp.buttons["About this map"].exists)
        capture("qa-map-foreground-restored", application: qaApp)

        let start = qaApp.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.40))
        let end = qaApp.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.44))
        start.press(forDuration: 0.1, thenDragTo: end)
        qaApp.pinch(withScale: 1.3, velocity: 0.5)
        sleep(2)
        XCTAssertTrue(qaApp.buttons["About this map"].exists)
        capture("qa-map-after-gestures", application: qaApp)
    }

    /// The TestFlight build this delivery expects. Update per upload; the tests
    /// refuse to install anything else that TestFlight happens to offer.
    private let expectedTestFlightVersion = "0.16.42"
    private let expectedTestFlightBuild = "Build 1"

    private func openTestFlightDetails(fresh: Bool = true) -> XCUIApplication {
        let tf = XCUIApplication(bundleIdentifier: "com.apple.TestFlight")
        // A running TestFlight can keep a stale detail page (an older build)
        // while its list already shows the new one; start it fresh.
        if fresh {
            tf.terminate()
            tf.launch()
            sleep(4)
        } else {
            tf.activate()
        }
        XCTAssertTrue(tf.wait(for: .runningForeground, timeout: 15))
        let details = tf.scrollViews["AppDetails"]
        if !fresh { return tf }
        if !details.exists {
            // TestFlight opened on its app list: open the Gensen detail page.
            let row = tf.staticTexts["Gensen"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(details.waitForExistence(timeout: 10))
        }
        details.swipeDown()
        details.swipeDown()
        return tf
    }

    private func assertExpectedTestFlightBuild(_ tf: XCUIApplication) {
        let version = tf.staticTexts["TestFlight.appDetails.shortVersion"].firstMatch
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        capture("testflight-details", application: tf)
        // The label spaces out the digits ("版本:0 . 16 . 42 Build 1").
        let label = version.label.replacingOccurrences(of: " ", with: "")
        XCTAssertTrue(label.contains(expectedTestFlightVersion)
                      && label.hasSuffix(expectedTestFlightBuild.replacingOccurrences(of: " ", with: "")),
                      "TestFlight offers \(version.label), not the expected build")
        XCTAssertEqual(tf.staticTexts["TestFlight.appDetails.title"].label, "Gensen")
    }

    /// Install only the expected Gensen build and wait for TestFlight's Open.
    func testInstallExpectedTestFlightBuild() {
        let tf = openTestFlightDetails()
        assertExpectedTestFlightBuild(tf)
        capture("testflight-before-install", application: tf)
        let install = tf.buttons["TestFlight.offerButton.install"]
        XCTAssertTrue(install.exists && install.isHittable)
        install.tap()
        sleep(3)
        capture("testflight-after-install-request", application: tf)
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if tf.alerts.count > 0 || system.alerts.count > 0 {
            capture("testflight-install-alert", application: system)
            return
        }
        let opened = tf.buttons["打开"].firstMatch.waitForExistence(timeout: 120)
        capture("testflight-install-finished", application: tf)
        XCTAssertTrue(opened, "TestFlight has not confirmed installation with Open")
    }

    /// Confirm TestFlight's "already installed" replacement for the expected build.
    func testConfirmExpectedTestFlightReplacement() {
        // Keep the pending "already installed" alert: do not restart TestFlight.
        let tf = openTestFlightDetails(fresh: false)
        assertExpectedTestFlightBuild(tf)
        let alert = tf.alerts["此 App 已经安装。"]
        XCTAssertTrue(alert.exists)
        alert.buttons["安装"].tap()
        let opened = tf.buttons["打开"].firstMatch.waitForExistence(timeout: 120)
        capture("testflight-installed", application: tf)
        XCTAssertTrue(opened, "TestFlight has not confirmed installation with Open")
    }

    /// Scripted walk for release checks: JOURNEY_STEPS (TEST_RUNNER_JOURNEY_STEPS via xcodebuild) is
    /// ";"-separated shot:<name> | tap:<x>,<y> (normalized) | wait:<seconds> | type:<JOURNEY_ variable> |
    /// drag:<x0>,<y0>,<x1>,<y1> | pinch:<scale> | tilt:<points>. Each tap
    /// is chosen from the previous screenshot; the app must be in the foreground or the walk stops. type: types the
    /// named test runner variable's value on the on-screen keyboard, so an account never appears in the steps.
    func testScriptedSteps() {
        let steps = ProcessInfo.processInfo.environment["JOURNEY_STEPS"] ?? "shot:current"
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        for step in steps.split(separator: ";") {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            switch parts[0] {
            case "shot": capture(parts[1])
            case "wait": sleep(UInt32(parts[1]) ?? 1)
            case "tap":
                XCTAssertEqual(app.state, .runningForeground, "Journey left the foreground; refusing to tap")
                let xy = parts[1].split(separator: ",").compactMap { Double($0) }
                guard xy.count == 2 else { continue }
                app.coordinate(withNormalizedOffset: CGVector(dx: xy[0], dy: xy[1])).tap()
            case "drag":
                // SEN-C-884: drag:<x0>,<y0>,<x1>,<y1> (normalized), one finger pressed briefly and moved.
                XCTAssertEqual(app.state, .runningForeground, "Journey left the foreground; refusing to drag")
                let xy = parts[1].split(separator: ",").compactMap { Double($0) }
                guard xy.count == 4 else { continue }
                app.coordinate(withNormalizedOffset: CGVector(dx: xy[0], dy: xy[1]))
                    .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: xy[2], dy: xy[3])))
            case "pinch":
                // SEN-C-884: pinch:<scale> about the screen's centre (above 1 spreads the fingers: zoom in).
                XCTAssertEqual(app.state, .runningForeground, "Journey left the foreground; refusing to pinch")
                guard let scale = Double(parts[1]), scale > 0 else { continue }
                app.pinch(withScale: CGFloat(scale), velocity: scale > 1 ? 1 : -1)
            case "tilt":
                // SEN-C-885: tilt:<points>, two fingers side by side pushed up together (down if negative): the map tilts.
                XCTAssertEqual(app.state, .runningForeground, "Journey left the foreground; refusing to tilt")
                guard let rise = Double(parts[1]) else { continue }
                twoFingerSwipe(up: CGFloat(rise))
            case "type":
                XCTAssertEqual(app.state, .runningForeground, "Journey left the foreground; refusing to type")
                guard parts[1].hasPrefix("JOURNEY_"), let text = ProcessInfo.processInfo.environment[parts[1]] else {
                    XCTFail("type: needs a set JOURNEY_ test runner variable")
                    return
                }
                typeOnKeyboard(text)
            default: continue
            }
        }
    }

    /// XCUIElement has no two-finger swipe, so the touches go through XCTest's own event synthesis (its unpublished
    /// XCPointerEventPath and XCSynthesizedEventRecord, as WebDriverAgent drives them), reached through the runtime.
    private func twoFingerSwipe(up rise: CGFloat) {
        guard let recordClass = NSClassFromString("XCSynthesizedEventRecord") as? NSObject.Type,
              let pathClass = NSClassFromString("XCPointerEventPath") as? NSObject.Type else {
            XCTFail("No XCTest event synthesis for two fingers")
            return
        }
        typealias NewRecord = @convention(c) (AnyObject, Selector, NSString, Int) -> AnyObject
        typealias NewPath = @convention(c) (AnyObject, Selector, CGPoint, Double) -> AnyObject
        typealias Move = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Void
        typealias Lift = @convention(c) (AnyObject, Selector, Double) -> Void
        typealias Add = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        typealias Synthesize = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool
        func call<T>(_ target: AnyObject, _ name: String, as type: T.Type) -> (T, Selector) {
            let selector = NSSelectorFromString(name)
            return (unsafeBitCast(target.method(for: selector), to: type), selector)
        }
        // +alloc through the runtime as well (Swift has no alloc); init consumes it, so it stays unretained here.
        func alloc(_ type: NSObject.Type) -> AnyObject { type.perform(NSSelectorFromString("alloc")).takeUnretainedValue() }
        let blank = alloc(recordClass)
        let (newRecord, newRecordSel) = call(blank, "initWithName:interfaceOrientation:", as: NewRecord.self)
        let record = newRecord(blank, newRecordSel, "two-finger swipe", UIInterfaceOrientation.portrait.rawValue)
        let frame = app.frame
        for x in [0.4, 0.6] {
            let start = CGPoint(x: frame.minX + frame.width * x, y: frame.minY + frame.height * 0.6)
            let blankPath = alloc(pathClass)
            let (newPath, newPathSel) = call(blankPath, "initForTouchAtPoint:offset:", as: NewPath.self)
            let path = newPath(blankPath, newPathSel, start, 0)
            let (move, moveSel) = call(path, "moveToPoint:atOffset:", as: Move.self)
            for step in 1...10 { move(path, moveSel, CGPoint(x: start.x, y: start.y - rise * CGFloat(step) / 10), 0.1 + 0.08 * Double(step)) }
            let (lift, liftSel) = call(path, "liftUpAtOffset:", as: Lift.self)
            lift(path, liftSel, 1.1)
            let (add, addSel) = call(record, "addPointerEventPath:", as: Add.self)
            add(record, addSel, path)
        }
        var error: NSError?
        let (synthesize, synthesizeSel) = call(record, "synthesizeWithError:", as: Synthesize.self)
        XCTAssertTrue(synthesize(record, synthesizeSel, &error), "Two-finger swipe not synthesized: \(String(describing: error))")
    }

    /// Godot's text field is not in the accessibility tree, so XCUIElement.typeText has nowhere to send keys: each
    /// character is tapped on the on-screen keyboard instead, switching planes (shift, more) until its key shows.
    private func typeOnKeyboard(_ text: String) {
        // A new simulator's first keyboard shows the slide-to-type introduction over the keys.
        let introduction = app.buttons["Continue"]
        if introduction.waitForExistence(timeout: 2) && introduction.isHittable {
            introduction.tap()
            sleep(1)
        }
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "No on-screen keyboard to type on")
        for character in text {
            var typed = false
            for attempt in 0..<8 {
                let key = keyboard.keys[String(character)]
                if key.exists && key.isHittable {
                    key.tap()
                    typed = true
                    break
                }
                let toggle = keyboard.descendants(matching: .any)[attempt % 2 == 0 ? "shift" : "more"].firstMatch
                guard toggle.exists else { break }
                toggle.tap()
            }
            XCTAssertTrue(typed, "No key on the on-screen keyboard for a character")
        }
    }

    private func capture(_ name: String, application: XCUIApplication? = nil) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let hierarchy = XCTAttachment(string: (application ?? app).debugDescription)
        hierarchy.name = name + "-hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
    }
}

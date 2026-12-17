import CoreGraphics
import XCTest
@testable import DotclickCore

final class NumberTextTests: XCTestCase {
    func testDecimalAcceptsWhatPeopleType() {
        XCTAssertEqual(NumberText.decimal("100"), 100)
        XCTAssertEqual(NumberText.decimal(" 1.5 "), 1.5)
        XCTAssertEqual(NumberText.decimal("1,5"), 1.5)          // European decimal comma
        XCTAssertEqual(NumberText.decimal("1,000"), 1000)       // thousands separator
        XCTAssertEqual(NumberText.decimal("12,345,678.5"), 12_345_678.5)
        XCTAssertEqual(NumberText.decimal("1 000"), 1000)
        XCTAssertEqual(NumberText.decimal("1\u{00A0}000"), 1000)
        XCTAssertEqual(NumberText.decimal(".5"), 0.5)
        XCTAssertEqual(NumberText.decimal("5."), 5)
        XCTAssertEqual(NumberText.decimal("0"), 0)
    }

    func testDecimalRejectsNonsenseThatDoubleAccepts() {
        for bad in ["inf", "Infinity", "nan", "NaN", "1e300", "1E3", "0x10", "-1", "+1", "abc", "1.2.3",
                    "1,2,3", ",", ".", "--", "1,5.2", "١٢", "9999999999999999"] {
            XCTAssertNil(NumberText.decimal(bad), "should reject \(bad)")
        }
        XCTAssertNil(NumberText.decimal(""))
        XCTAssertNil(NumberText.decimal("   "))
    }

    func testWhole() {
        XCTAssertEqual(NumberText.whole("1000"), 1000)
        XCTAssertEqual(NumberText.whole("1,000"), 1000)
        XCTAssertEqual(NumberText.whole("1.000"), 1000)
        XCTAssertEqual(NumberText.whole("1 000 000"), 1_000_000)
        XCTAssertEqual(NumberText.whole("0"), 0)
        for bad in ["1.5", "1,5", "-3", "+3", "inf", "1e3", "ten", "1,00", "1,0000", "12,34,567"] {
            XCTAssertNil(NumberText.whole(bad), "should reject \(bad)")
        }
    }
}

final class DurationTests: XCTestCase {
    func ok(_ boxes: [String]) -> Double? { try? Duration.parse(boxes, name: "Interval").get() }
    func err(_ boxes: [String]) -> InputError? {
        if case .failure(let e) = Duration.parse(boxes, name: "Interval") { return e }
        return nil
    }

    func testSumsBoxes() {
        XCTAssertEqual(ok(["0", "0", "0", "100"]), 0.1)
        XCTAssertEqual(ok(["1", "2", "3", "4"])!, 3723.004, accuracy: 1e-9)
        XCTAssertEqual(ok(["", "", "", ""]), 0)
        XCTAssertEqual(ok(["", "", "1,5", ""]), 1.5)
        XCTAssertEqual(ok(["0", "0", "0", "1,000"]), 1)
    }

    func testRejectsInfiniteAndHugeValues() {
        // These used to crash the app (Double("inf") flowed into Int(...)).
        XCTAssertEqual(err(["0", "0", "inf", "0"]), InputError(.notANumber, field: "Interval S", index: 2))
        XCTAssertEqual(err(["1e300", "0", "0", "0"]), InputError(.notANumber, field: "Interval H", index: 0))
        XCTAssertEqual(err(["0", "0", "nan", "0"])?.index, 2)
        XCTAssertEqual(err(["0", "-5", "0", "0"])?.index, 1)
        XCTAssertEqual(err(["25", "0", "0", "0"])?.kind, .tooLong(maxSeconds: 86400))
        XCTAssertEqual(err(["24", "0", "0", "1"])?.kind, .tooLong(maxSeconds: 86400))
        XCTAssertEqual(ok(["24", "0", "0", "0"]), 86400)
        XCTAssertEqual(err(["0", "0", "999999999999", "0"])?.kind, .tooLong(maxSeconds: 86400))
    }

    func testMessagesNameTheBox() {
        XCTAssertEqual(err(["0", "0", "abc", "0"])?.message, "Interval S: enter a number, like 1.5")
        XCTAssertEqual(err(["30", "0", "0", "0"])?.message, "Interval: 1 day at most")
    }

    func testFormatRemainingIsSafeForAnyInput() {
        XCTAssertEqual(Duration.formatRemaining(3), "3s")
        XCTAssertEqual(Duration.formatRemaining(2.1), "3s")
        XCTAssertEqual(Duration.formatRemaining(65), "1:05")
        XCTAssertEqual(Duration.formatRemaining(3605), "1:00:05")
        XCTAssertEqual(Duration.formatRemaining(0), "0s")
        XCTAssertEqual(Duration.formatRemaining(-4), "0s")
        XCTAssertEqual(Duration.formatRemaining(.infinity), "0s")
        XCTAssertEqual(Duration.formatRemaining(.nan), "0s")
        XCTAssertEqual(Duration.formatRemaining(1e300), "240:00:00") // capped, never traps
    }
}

final class CountTests: XCTestCase {
    func testBlankAndZeroMeanUnlimited() {
        XCTAssertEqual(try Count.parse("").get(), 0)
        XCTAssertEqual(try Count.parse("0").get(), 0)
    }

    func testThousandsSeparators() {
        // "1,000" used to parse as nil and silently become 0 = click forever.
        XCTAssertEqual(try Count.parse("1,000").get(), 1000)
        XCTAssertEqual(try Count.parse("1 000").get(), 1000)
        XCTAssertEqual(try Count.parse("25").get(), 25)
    }

    func testBadCountIsAnErrorNotUnlimited() {
        for bad in ["-1", "abc", "1.5", "inf", "1e9", "1,0x0"] {
            guard case .failure(let e) = Count.parse(bad) else { return XCTFail("should reject \(bad)") }
            XCTAssertEqual(e.kind, .notAWholeNumber)
            XCTAssertEqual(e.field, "Clicks")
            XCTAssertEqual(e.message, "Clicks: enter a whole number, like 1000")
        }
        guard case .failure(let e) = Count.parse("2,000,000,000") else { return XCTFail() }
        XCTAssertEqual(e.kind, .tooMany(max: 1_000_000_000))
        XCTAssertEqual(e.message, "Clicks: 1,000,000,000 at most")
    }

    func testFormat() {
        XCTAssertEqual(Count.format(0), "0")
        XCTAssertEqual(Count.format(999), "999")
        XCTAssertEqual(Count.format(1284), "1,284")
        XCTAssertEqual(Count.format(1_000_000), "1,000,000")
    }
}

final class ScreenMathTests: XCTestCase {
    // A 1440x900 primary display and a 1920x1080 display to its right, tops aligned.
    let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let right = CGRect(x: 1440, y: -180, width: 1920, height: 1080)
    let dot = CGSize(width: 34, height: 34)

    func testCoordinateConversionRoundTrips() {
        let p = CGPoint(x: 100, y: 200)
        let cg = ScreenMath.appKitToCG(p, primaryHeight: 900)
        XCTAssertEqual(cg, CGPoint(x: 100, y: 700))
        XCTAssertEqual(ScreenMath.cgToAppKit(cg, primaryHeight: 900), p)
        // Top-left of the primary display is (0, 900) in AppKit and (0, 0) in CoreGraphics.
        XCTAssertEqual(ScreenMath.appKitToCG(CGPoint(x: 0, y: 900), primaryHeight: 900), .zero)
        // A point on a display below the primary has negative AppKit y and large CG y.
        XCTAssertEqual(ScreenMath.appKitToCG(CGPoint(x: 10, y: -100), primaryHeight: 900).y, 1000)
    }

    func testClampKeepsVisibleDots() {
        let o = CGPoint(x: 500, y: 400)
        XCTAssertEqual(ScreenMath.clamp(origin: o, size: dot, screens: [primary, right]), o)
        let onSecond = CGPoint(x: 2000, y: 0)
        XCTAssertEqual(ScreenMath.clamp(origin: onSecond, size: dot, screens: [primary, right]), onSecond)
    }

    func testClampPullsDotsFromUnpluggedDisplay() {
        // The dot was on the right-hand display, which is gone now.
        let p = ScreenMath.clamp(origin: CGPoint(x: 2500, y: 300), size: dot, screens: [primary])
        XCTAssertEqual(p, CGPoint(x: 1440 - 34, y: 300))
        // Far below and left of everything: lands in the bottom-left corner.
        XCTAssertEqual(ScreenMath.clamp(origin: CGPoint(x: -900, y: -900), size: dot, screens: [primary]), .zero)
    }

    func testClampNudgesHalfVisibleDots() {
        let p = ScreenMath.clamp(origin: CGPoint(x: 1430, y: 890), size: dot, screens: [primary])
        XCTAssertEqual(p, CGPoint(x: 1406, y: 866))
    }

    func testClampHandlesGarbage() {
        let p = ScreenMath.clamp(origin: CGPoint(x: CGFloat.nan, y: .infinity), size: dot, screens: [primary])
        XCTAssertEqual(p, CGPoint(x: 720 - 17, y: 450 - 17))
        XCTAssertEqual(ScreenMath.clamp(origin: CGPoint(x: 5, y: 5), size: dot, screens: []), CGPoint(x: 5, y: 5))
    }

    func testFailsafeCorner() {
        let screens = [primary, right]
        XCTAssertTrue(ScreenMath.isInFailsafeCorner(CGPoint(x: 0, y: 900), screens: screens))
        XCTAssertTrue(ScreenMath.isInFailsafeCorner(CGPoint(x: 2, y: 898), screens: screens))
        XCTAssertTrue(ScreenMath.isInFailsafeCorner(CGPoint(x: 1440, y: 900), screens: screens)) // second display's corner
        XCTAssertFalse(ScreenMath.isInFailsafeCorner(CGPoint(x: 10, y: 900), screens: screens))
        XCTAssertFalse(ScreenMath.isInFailsafeCorner(CGPoint(x: 0, y: 880), screens: screens))
        XCTAssertFalse(ScreenMath.isInFailsafeCorner(CGPoint(x: 720, y: 450), screens: screens))
        XCTAssertFalse(ScreenMath.isInFailsafeCorner(CGPoint(x: 1439, y: 0), screens: screens)) // bottom-right
        XCTAssertFalse(ScreenMath.isInFailsafeCorner(.zero, screens: []))
    }
}

final class ChromeScriptTests: XCTestCase {
    func testOnlyAllowlistedBrowsers() {
        XCTAssertNil(ChromeScript.pageClick(bundle: "com.apple.Safari", windowID: 1, tabID: 1, x: 1, y: 1, backingScale: 2, button: 0, times: 1))
        XCTAssertNil(ChromeScript.pageClick(bundle: "com.google.Chrome\" to do shell script \"x", windowID: 1, tabID: 1, x: 1, y: 1,
                                            backingScale: 2, button: 0, times: 1))
        XCTAssertNil(ChromeScript.windowLookup(bundle: "com.evil.app", x: 1, y: 1))
        XCTAssertNotNil(ChromeScript.windowLookup(bundle: "com.google.Chrome", x: 1, y: 1))
    }

    func testRejectsBadNumbers() {
        func s(_ x: Double, _ scale: Double = 2, button: Int = 0, times: Int = 1, id: Int = 7, tab: Int = 3) -> String? {
            ChromeScript.pageClick(bundle: "com.google.Chrome", windowID: id, tabID: tab, x: x, y: 10, backingScale: scale, button: button, times: times)
        }
        XCTAssertNil(s(.nan))
        XCTAssertNil(s(.infinity))
        XCTAssertNil(s(1e300))
        XCTAssertNil(s(10, 0))
        XCTAssertNil(s(10, button: 1))
        XCTAssertNil(s(10, times: 3))
        XCTAssertNil(s(10, id: 0))
        XCTAssertNil(s(10, tab: 0))
        XCTAssertNil(ChromeScript.windowLookup(bundle: "com.google.Chrome", x: .nan, y: 0))
        XCTAssertNotNil(s(10))
    }

    func testScriptContainsOnlyFormattedNumbers() throws {
        let script = try XCTUnwrap(ChromeScript.pageClick(bundle: "com.brave.Browser", windowID: 42, tabID: 9, x: 12.5, y: 300,
                                                          backingScale: 2, button: 2, times: 2))
        XCTAssertTrue(script.hasPrefix("with timeout of 2 seconds\ntell application id \"com.brave.Browser\" to execute tab id 9 of window id 42 javascript \""))
        XCTAssertTrue(script.hasSuffix("(12.500,300.000,2.000,2,2)\"\nend timeout"))
        // The JavaScript must not contain a double quote, which would end the AppleScript string.
        XCTAssertFalse(ChromeScript.pageClickJS.contains("\""))
        XCTAssertFalse(ChromeScript.pageClickJS.contains("\\"))
    }

    func testNumbersIgnoreLocale() {
        // German and French locales use a decimal comma; the script must not.
        XCTAssertEqual(ChromeScript.number(1234.5), "1234.500")
        XCTAssertEqual(ChromeScript.number(-0.25), "-0.250")
    }
}

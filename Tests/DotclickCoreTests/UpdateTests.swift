import Foundation
import Security
import XCTest
@testable import DotclickCore

final class VersionTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(Version.parse("1.2.3"), [1, 2, 3])
        XCTAssertEqual(Version.parse("v1.10"), [1, 10])
        XCTAssertNil(Version.parse("1.2.3-beta"))
        XCTAssertNil(Version.parse("1..2"))
        XCTAssertNil(Version.parse(""))
        XCTAssertNil(Version.parse("one"))
        XCTAssertNil(Version.parse("1.2.3.4.5"))
        XCTAssertNil(Version.parse("99999999"))
        XCTAssertEqual(Version.clean("v1.1.0"), "1.1.0")
    }

    func testCompare() {
        XCTAssertTrue(Version.isNewer("1.1.0", than: "1.0.0"))
        XCTAssertTrue(Version.isNewer("v1.10.0", than: "1.9.9"))   // numeric, not text
        XCTAssertTrue(Version.isNewer("2", than: "1.99"))
        XCTAssertTrue(Version.isNewer("1.0.1", than: "1"))
        XCTAssertFalse(Version.isNewer("1.0.0", than: "1.0.0"))
        XCTAssertFalse(Version.isNewer("1.1", than: "1.1.0"))
        XCTAssertFalse(Version.isNewer("1.0.0", than: "1.1.0"))
        XCTAssertFalse(Version.isNewer("garbage", than: "1.0.0"))
        XCTAssertFalse(Version.isNewer("1.2.0", than: "garbage"))
    }
}

final class URLRuleTests: XCTestCase {
    func u(_ s: String) -> URL { URL(string: s)! }

    func testAssets() {
        XCTAssertTrue(URLRules.isAllowedAsset(u("https://github.com/runtuck/dotclick/releases/download/v1.1.0/Dotclick-1.1.0.zip")))
        XCTAssertTrue(URLRules.isAllowedAsset(u("https://GitHub.com/runtuck/Dotclick/releases/download/v1.1.0/x.zip")))
        for bad in ["http://github.com/runtuck/dotclick/releases/download/v1/x.zip",
                    "https://github.com.evil.com/runtuck/dotclick/releases/download/v1/x.zip",
                    "https://evil.com/runtuck/dotclick/releases/download/v1/x.zip",
                    "https://github.com/someone/dotclick/releases/download/v1/x.zip",
                    "https://github.com/runtuck/dotclick-fake/releases/download/v1/x.zip",
                    "https://github.com:8443/runtuck/dotclick/releases/download/v1/x.zip",
                    "https://user@github.com/runtuck/dotclick/releases/download/v1/x.zip",
                    "https://github.com/runtuck/dotclick/releases/download/../../../other/x.zip",
                    "https://github.com/runtuck/dotclick/archive/main.zip",
                    "https://github.com/runtuck/dotclick%2freleases/download/v1/x.zip",
                    "https://github.com/runtuck/dotclick/releases/download/%2e%2e/x.zip"] {
            XCTAssertFalse(URLRules.isAllowedAsset(u(bad)), bad)
        }
    }

    func testRedirectsAndPages() {
        XCTAssertTrue(URLRules.isAllowedRedirect(u("https://release-assets.githubusercontent.com/a/b?sig=1")))
        XCTAssertTrue(URLRules.isAllowedRedirect(u("https://objects.githubusercontent.com/x")))
        XCTAssertFalse(URLRules.isAllowedRedirect(u("http://objects.githubusercontent.com/x")))
        XCTAssertFalse(URLRules.isAllowedRedirect(u("https://githubusercontent.com.evil.com/x")))
        XCTAssertFalse(URLRules.isAllowedRedirect(u("https://evil.com/x")))
        XCTAssertFalse(URLRules.isAllowedRedirect(u("https://gist.githubusercontent.com/x")))
        XCTAssertTrue(URLRules.isAllowedPage(u("https://github.com/runtuck/dotclick/releases/tag/v1.1.0")))
        XCTAssertFalse(URLRules.isAllowedPage(u("https://github.com/other/repo")))
        XCTAssertFalse(URLRules.isAllowedPage(u("javascript:alert(1)")))
        XCTAssertFalse(URLRules.isAllowedPage(u("https://x@github.com/runtuck/dotclick/releases")))
    }
}

final class ChecksumTests: XCTestCase {
    let hex = String(repeating: "ab", count: 32)

    func testExpected() {
        XCTAssertEqual(Checksum.expected(in: "\(hex)  Dotclick-1.1.0.zip\n", for: "Dotclick-1.1.0.zip"), hex)
        XCTAssertEqual(Checksum.expected(in: "\(hex.uppercased()) *Dotclick-1.1.0.zip", for: "Dotclick-1.1.0.zip"), hex)
        XCTAssertEqual(Checksum.expected(in: hex, for: "Dotclick-1.1.0.zip"), hex)
        XCTAssertNil(Checksum.expected(in: "\(hex)  Other.zip", for: "Dotclick-1.1.0.zip"))
        XCTAssertNil(Checksum.expected(in: "abc  Dotclick-1.1.0.zip", for: "Dotclick-1.1.0.zip"))
        XCTAssertNil(Checksum.expected(in: "", for: "Dotclick-1.1.0.zip"))
    }

    func testFileHash() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("dc-hash-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: f)
        defer { try? FileManager.default.removeItem(at: f) }
        XCTAssertEqual(try Checksum.sha256Hex(of: f), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

final class ReleaseParserTests: XCTestCase {
    static func json(tag: String = "v1.1.0", page: String = "https://github.com/runtuck/dotclick/releases/tag/v1.1.0",
                     zipURL: String? = nil, sumURL: String? = nil) -> Data {
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let base = "https://github.com/runtuck/dotclick/releases/download/\(tag)/"
        let obj: [String: Any] = [
            "tag_name": tag, "html_url": page,
            "assets": [
                ["name": "Dotclick-\(v).zip", "browser_download_url": zipURL ?? base + "Dotclick-\(v).zip"],
                ["name": "Dotclick-\(v).zip.sha256", "browser_download_url": sumURL ?? base + "Dotclick-\(v).zip.sha256"],
            ],
        ]
        return try! JSONSerialization.data(withJSONObject: obj)
    }

    func testParsesRealShape() throws {
        let r = try ReleaseParser.parse(Self.json())
        XCTAssertEqual(r.version, "1.1.0")
        XCTAssertEqual(r.zip.lastPathComponent, "Dotclick-1.1.0.zip")
        XCTAssertEqual(r.checksum.lastPathComponent, "Dotclick-1.1.0.zip.sha256")
    }

    func testRejectsForeignHostsAndJunk() {
        XCTAssertThrowsError(try ReleaseParser.parse(Self.json(zipURL: "https://evil.com/Dotclick-1.1.0.zip")))
        XCTAssertThrowsError(try ReleaseParser.parse(Self.json(sumURL: "https://github.com/x/y/releases/download/v1/a.sha256")))
        XCTAssertThrowsError(try ReleaseParser.parse(Self.json(page: "https://evil.com/")))
        XCTAssertThrowsError(try ReleaseParser.parse(Self.json(tag: "nightly")))
        XCTAssertThrowsError(try ReleaseParser.parse(Data("not json".utf8)))
        XCTAssertThrowsError(try ReleaseParser.parse(Data(count: 2_000_000)))
    }
}

// MARK: - Whole update flow, no network: requests are answered by a stub.

final class StubProtocol: URLProtocol {
    static var responses: [String: (Int, Data)] = [:]
    static var seen: [URLRequest] = []
    static var redirects: [String: String] = [:]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.seen.append(request)
        let key = request.url!.absoluteString
        if let to = Self.redirects[key], let toURL = URL(string: to) {
            let r = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": to])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: toURL), redirectResponse: r)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        guard let (code, body) = Self.responses[key] else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let r = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class UpdateFlowTests: XCTestCase {
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("dc-update-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        StubProtocol.responses = [:]
        StubProtocol.seen = []
        StubProtocol.redirects = [:]
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    @discardableResult
    func sh(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = Array(args.dropFirst())
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try! p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// A tiny signed app bundle.
    func makeApp(at folder: URL, version: String, bundleID: String = UpdateConfig.bundleID) -> URL {
        let app = folder.appendingPathComponent("Dotclick.app")
        let macos = app.appendingPathComponent("Contents/MacOS")
        try! FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)
        let exe = macos.appendingPathComponent("Dotclick")
        try! "#!/bin/sh\necho \(version)\n".write(to: exe, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        let plist: NSDictionary = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version,
                                   "CFBundleExecutable": "Dotclick", "CFBundlePackageType": "APPL", "CFBundleName": "Dotclick"]
        plist.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
        XCTAssertEqual(sh(["/usr/bin/codesign", "--force", "--sign", "-", app.path]), 0)
        return app
    }

    /// Publishes a fake release through the stub. Returns the zip's real hash.
    @discardableResult
    func publish(version: String, bundleID: String = UpdateConfig.bundleID, badSum: Bool = false, tamper: Bool = false) -> String {
        let src = dir.appendingPathComponent("src-\(version)")
        let app = makeApp(at: src, version: version, bundleID: bundleID)
        if tamper { try! "#!/bin/sh\necho evil\n".write(to: app.appendingPathComponent("Contents/MacOS/Dotclick"), atomically: true, encoding: .utf8) }
        let zip = dir.appendingPathComponent("Dotclick-\(version).zip")
        XCTAssertEqual(sh(["/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path]), 0)
        let hash = try! Checksum.sha256Hex(of: zip)
        let base = "https://github.com/runtuck/dotclick/releases/download/v\(version)/"
        StubProtocol.responses = [
            UpdateConfig.apiURL.absoluteString: (200, ReleaseParserTests.json(tag: "v\(version)")),
            base + "Dotclick-\(version).zip": (200, try! Data(contentsOf: zip)),
            base + "Dotclick-\(version).zip.sha256": (200, Data("\(badSum ? String(repeating: "0", count: 64) : hash)  Dotclick-\(version).zip\n".utf8)),
        ]
        return hash
    }

    func installed(_ app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    func testFullUpdate() async throws {
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.0.0")
        publish(version: "1.1.0")
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        let release = try await engine.latest()
        XCTAssertEqual(release.version, "1.1.0")
        let newApp = try await engine.prepare(release, currentVersion: "1.0.0", currentApp: current)
        try UpdateEngine.install(newApp, over: current)
        XCTAssertEqual(installed(current), "1.1.0")
        // Nothing about the user was sent: no cookies, a fixed user agent, only GitHub URLs.
        for r in StubProtocol.seen {
            XCTAssertNil(r.value(forHTTPHeaderField: "Cookie"))
            XCTAssertEqual(r.value(forHTTPHeaderField: "Accept-Language"), "en")
            XCTAssertEqual(r.url?.host, r.url == UpdateConfig.apiURL ? "api.github.com" : "github.com")
        }
        XCTAssertEqual(StubProtocol.seen.count, 3)
    }

    func testChecksumMismatchInstallsNothing() async throws {
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.0.0")
        publish(version: "1.1.0", badSum: true)
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        let release = try await engine.latest()
        do {
            _ = try await engine.prepare(release, currentVersion: "1.0.0", currentApp: current)
            XCTFail("should refuse")
        } catch { XCTAssertEqual(error as? UpdateError, .checksumMismatch) }
        XCTAssertEqual(installed(current), "1.0.0")
    }

    func testWrongBundleIDRefused() async throws {
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.0.0")
        publish(version: "1.1.0", bundleID: "com.evil.app")
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        let release = try await engine.latest()
        do {
            _ = try await engine.prepare(release, currentVersion: "1.0.0", currentApp: current)
            XCTFail("should refuse")
        } catch { XCTAssertEqual(error as? UpdateError, .wrongApp("bundle id")) }
    }

    func testBrokenSignatureRefused() async throws {
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.0.0")
        publish(version: "1.1.0", tamper: true)
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        let release = try await engine.latest()
        do {
            _ = try await engine.prepare(release, currentVersion: "1.0.0", currentApp: current)
            XCTFail("should refuse")
        } catch { XCTAssertEqual(error as? UpdateError, .wrongApp("signature")) }
    }

    func testNotNewerRefused() async throws {
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.1.0")
        publish(version: "1.1.0")
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        let release = try await engine.latest()
        do {
            _ = try await engine.prepare(release, currentVersion: "1.1.0", currentApp: current)
            XCTFail("should refuse")
        } catch { XCTAssertEqual(error as? UpdateError, .wrongApp("not newer")) }
    }

    func testRedirectToForeignHostRefused() async throws {
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.0.0")
        let hash = publish(version: "1.1.0")
        _ = hash
        let zipURL = "https://github.com/runtuck/dotclick/releases/download/v1.1.0/Dotclick-1.1.0.zip"
        StubProtocol.redirects[zipURL] = "https://evil.example.com/Dotclick-1.1.0.zip"
        StubProtocol.responses["https://evil.example.com/Dotclick-1.1.0.zip"] = StubProtocol.responses[zipURL]
        StubProtocol.responses[zipURL] = nil
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        let release = try await engine.latest()
        do {
            _ = try await engine.prepare(release, currentVersion: "1.0.0", currentApp: current)
            XCTFail("should refuse")
        } catch {}
        XCTAssertFalse(StubProtocol.seen.contains { $0.url?.host == "evil.example.com" })
        XCTAssertEqual(installed(current), "1.0.0")
    }

    func testRedirectToGitHubCDNFollowed() async throws {
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.0.0")
        publish(version: "1.1.0")
        let zipURL = "https://github.com/runtuck/dotclick/releases/download/v1.1.0/Dotclick-1.1.0.zip"
        let cdn = "https://release-assets.githubusercontent.com/github-production-release-asset/1/abc"
        StubProtocol.responses[cdn] = StubProtocol.responses[zipURL]
        StubProtocol.redirects[zipURL] = cdn
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        let release = try await engine.latest()
        let newApp = try await engine.prepare(release, currentVersion: "1.0.0", currentApp: current)
        try UpdateEngine.install(newApp, over: current)
        XCTAssertEqual(installed(current), "1.1.0")
    }

    func testWontReplaceSomethingThatIsNotDotclick() throws {
        let folder = dir.appendingPathComponent("build")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let newApp = makeApp(at: dir.appendingPathComponent("new"), version: "1.1.0")
        XCTAssertThrowsError(try UpdateEngine.install(newApp, over: folder))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    func testUpdateNotSignedWithReleaseCertificateRefused() async throws {
        // The fake release is ad-hoc signed: valid, but not Dotclick's release certificate.
        let current = makeApp(at: dir.appendingPathComponent("Applications"), version: "1.0.0")
        publish(version: "1.1.0")
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self])
        let release = try await engine.latest()
        do {
            _ = try await engine.prepare(release, currentVersion: "1.0.0", currentApp: current)
            XCTFail("should refuse")
        } catch { XCTAssertEqual(error as? UpdateError, .wrongApp("signature")) }
        XCTAssertEqual(installed(current), "1.0.0")
    }

    func testRequirementParses() {
        var req: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(UpdateConfig.signingRequirement as CFString, [], &req), errSecSuccess)
        XCTAssertTrue(UpdateConfig.signingRequirement.contains("io.github.runtuck.dotclick"))
    }

    func testOfflineIsQuiet() async {
        StubProtocol.responses = [:]
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        do { _ = try await engine.latest(); XCTFail() } catch { XCTAssertEqual(error as? UpdateError, .offline) }
        XCTAssertEqual(UpdateError.offline.message, "Couldn't reach GitHub.")
    }

    func testRateLimited() async {
        StubProtocol.responses = [UpdateConfig.apiURL.absoluteString: (403, Data())]
        let engine = UpdateEngine(protocolClasses: [StubProtocol.self], requirement: nil)
        do { _ = try await engine.latest(); XCTFail() } catch {
            XCTAssertEqual(error as? UpdateError, .badResponse("GitHub asked to try again later."))
        }
    }

    func testReadOnlyFolderGivesClearMessage() throws {
        let folder = dir.appendingPathComponent("Locked")
        let current = makeApp(at: folder, version: "1.0.0")
        let newApp = makeApp(at: dir.appendingPathComponent("new"), version: "1.1.0")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        XCTAssertThrowsError(try UpdateEngine.install(newApp, over: current)) { e in
            guard case .notWritable = e as? UpdateError else { return XCTFail("\(e)") }
        }
        XCTAssertEqual(installed(current), "1.0.0")
        let translocated = URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/Dotclick.app")
        XCTAssertThrowsError(try UpdateEngine.install(newApp, over: translocated)) { e in
            XCTAssertEqual(e as? UpdateError, .translocated)
        }
    }
}

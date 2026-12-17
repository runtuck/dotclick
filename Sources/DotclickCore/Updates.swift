import CryptoKit
import Foundation
import Security

/// Update check and one-click update, matching Desk Deck's behaviour.
///
/// Check: one HTTPS GET to api.github.com for this repo's latest release, with a fixed
/// User-Agent and nothing else about the user or the Mac (no cookies, no cache, no identifiers).
/// Update: only when the user clicks Update. Downloads the release zip and its .sha256 file from
/// github.com, refuses on any mismatch, unpacks with ditto into a temporary folder on the same
/// volume, checks the bundle id, version and code signature, then swaps it in for the running app.
public enum UpdateConfig {
    public static let repo = "runtuck/dotclick"
    public static let appName = "Dotclick"
    public static let bundleID = "io.github.runtuck.dotclick"
    public static let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    public static let releasesPage = URL(string: "https://github.com/\(repo)/releases/latest")!
    public static let userAgent = "Dotclick-update-check"
    public static let maxAPIBytes = 1_000_000
    public static let maxZipBytes = 60_000_000
    /// Updates must be signed with Dotclick's release certificate ("runtuck Dotclick", from 1.1.2).
    /// Keeps the Accessibility permission across updates and refuses builds signed by anyone else.
    public static let signingRequirement = "identifier \"io.github.runtuck.dotclick\" and certificate leaf = H\"e7144c5de74aad5269745cddbad2f313dd1ec0c1\""
}

// MARK: - Versions

public enum Version {
    /// "1.2.3" or "v1.2.3" -> [1, 2, 3]. Anything else (pre-release suffixes, letters) is nil.
    public static func parse(_ text: String) -> [Int]? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 6, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else { return nil }
            out.append(n)
        }
        return out
    }

    /// True when `latest` is a higher version than `current` (1.10 > 1.9, 1.1 == 1.1.0).
    public static func isNewer(_ latest: String, than current: String) -> Bool {
        guard let a = parse(latest), let b = parse(current) else { return false }
        let n = max(a.count, b.count)
        let pa = a + Array(repeating: 0, count: n - a.count)
        let pb = b + Array(repeating: 0, count: n - b.count)
        return pa.lexicographicallyPrecedes(pb) == false && pa != pb
    }

    /// "v1.2.0" -> "1.2.0" (only for valid versions).
    public static func clean(_ text: String) -> String? {
        guard let p = parse(text) else { return nil }
        return p.map(String.init).joined(separator: ".")
    }
}

// MARK: - URL rules

public enum URLRules {
    /// Release downloads must be https://github.com/runtuck/dotclick/releases/download/...
    public static func isAllowedAsset(_ url: URL) -> Bool {
        guard url.scheme == "https", url.host?.lowercased() == "github.com", url.port == nil,
              url.user == nil, url.password == nil else { return false }
        let prefix = "/\(UpdateConfig.repo)/releases/download/"
        let path = url.path
        let raw = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? "").lowercased()
        return path.lowercased().hasPrefix(prefix) && !path.contains("..") && !raw.contains("%2f") && !raw.contains("%2e")
    }

    /// The release page shown as "What's new".
    public static func isAllowedPage(_ url: URL) -> Bool {
        url.scheme == "https" && url.host?.lowercased() == "github.com" && url.port == nil
            && url.user == nil && url.password == nil && !url.path.contains("..")
            && url.path.lowercased().hasPrefix("/\(UpdateConfig.repo)/")
    }

    /// GitHub serves asset downloads by redirecting to its own download hosts. Redirects are
    /// followed only over https to github.com or GitHub's release download hosts.
    public static func isAllowedRedirect(_ url: URL) -> Bool {
        guard url.scheme == "https", url.port == nil, let host = url.host?.lowercased() else { return false }
        return ["github.com", "api.github.com", "objects.githubusercontent.com",
                "release-assets.githubusercontent.com"].contains(host)
    }
}

// MARK: - Release info

public struct Release: Equatable {
    public let version: String
    public let page: URL
    public let zip: URL
    public let checksum: URL
}

public enum UpdateError: Error, Equatable {
    case offline
    case timedOut
    case badResponse(String)
    case checksumMismatch
    case wrongApp(String)
    case translocated
    case notWritable(String)
    case failed(String)

    public var message: String {
        switch self {
        case .offline: return "Couldn't reach GitHub."
        case .timedOut: return "GitHub took too long to answer. Try again later."
        case .badResponse(let why): return "Couldn't check: \(why)"
        case .checksumMismatch: return "The download didn't match its checksum, so nothing was installed."
        case .wrongApp(let why): return "The download isn't a valid Dotclick update (\(why)), so nothing was installed."
        case .translocated:
            return "macOS is running Dotclick from a temporary location. Move it to your Applications folder, open it from there, then update."
        case .notWritable(let folder):
            return "Dotclick can't replace itself in \(folder). Download the new version from the release page instead."
        case .failed(let why): return "The update didn't finish: \(why)"
        }
    }
}

public enum ReleaseParser {
    /// Reads GitHub's "latest release" JSON. Picks Dotclick-<version>.zip and its .sha256.
    public static func parse(_ data: Data) throws -> Release {
        guard data.count <= UpdateConfig.maxAPIBytes,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.badResponse("GitHub sent something unexpected.")
        }
        guard let tag = obj["tag_name"] as? String, let version = Version.clean(tag) else {
            throw UpdateError.badResponse("the latest release has no version number.")
        }
        guard let pageText = obj["html_url"] as? String, let page = URL(string: pageText), URLRules.isAllowedPage(page) else {
            throw UpdateError.badResponse("the release page address is not on github.com/\(UpdateConfig.repo).")
        }
        let assets = obj["assets"] as? [[String: Any]] ?? []
        func asset(_ name: String) -> URL? {
            for a in assets where (a["name"] as? String) == name {
                if let s = a["browser_download_url"] as? String, let u = URL(string: s), URLRules.isAllowedAsset(u) { return u }
            }
            return nil
        }
        let zipName = "\(UpdateConfig.appName)-\(version).zip"
        guard let zip = asset(zipName), let sum = asset(zipName + ".sha256") else {
            throw UpdateError.badResponse("release \(version) has no \(zipName) with a checksum.")
        }
        return Release(version: version, page: page, zip: zip, checksum: sum)
    }
}

// MARK: - Checksums

public enum Checksum {
    public static func sha256Hex(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The hash for `fileName` from a `shasum -a 256` style file ("<hex>  <name>"). A file with a
    /// single bare hash also counts. Returns lowercase hex, or nil.
    public static func expected(in text: String, for fileName: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for line in lines {
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard let hex = parts.first.map({ String($0).lowercased() }), isHex64(hex) else { continue }
            if parts.count == 1 && lines.count == 1 { return hex }
            if parts.count == 2 {
                var name = parts[1].trimmingCharacters(in: .whitespaces)
                if name.hasPrefix("*") { name.removeFirst() }
                if name == fileName { return hex }
            }
        }
        return nil
    }

    static func isHex64(_ s: String) -> Bool {
        s.count == 64 && s.allSatisfy { $0.isHexDigit && $0.isASCII }
    }
}

// MARK: - Engine

public final class UpdateEngine: NSObject, URLSessionTaskDelegate {
    private var session: URLSession!
    private let apiURL: URL

    /// `protocolClasses` lets tests answer requests without the network.
    /// Code requirement a downloaded update must meet. Tests use nil (fake, ad-hoc signed apps).
    let requirement: String?

    public init(apiURL: URL = UpdateConfig.apiURL, protocolClasses: [AnyClass]? = nil,
                requirement: String? = UpdateConfig.signingRequirement) {
        self.apiURL = apiURL
        self.requirement = requirement
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 600 // a slow connection can still fetch the zip
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["User-Agent": UpdateConfig.userAgent, "Accept-Language": "en"]
        if let protocolClasses { config.protocolClasses = protocolClasses }
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(URLRules.isAllowedRedirect) == true ? request : nil)
    }

    private func request(_ url: URL, accept: String, timeout: TimeInterval = 15) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.setValue(accept, forHTTPHeaderField: "Accept")
        return r
    }

    private static func mapNetwork(_ error: Error) -> UpdateError {
        if let e = error as? UpdateError { return e }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut { return .timedOut }
        if ns.domain == NSURLErrorDomain { return .offline }
        return .failed(error.localizedDescription)
    }

    /// The latest published release.
    public func latest() async throws -> Release {
        do {
            let (data, response) = try await session.data(for: request(apiURL, accept: "application/vnd.github+json"))
            guard let http = response as? HTTPURLResponse else { throw UpdateError.badResponse("no answer.") }
            if http.statusCode == 404 { throw UpdateError.badResponse("no release published yet.") }
            if http.statusCode == 403 || http.statusCode == 429 { throw UpdateError.badResponse("GitHub asked to try again later.") }
            guard http.statusCode == 200 else { throw UpdateError.badResponse("GitHub answered \(http.statusCode).") }
            return try ReleaseParser.parse(data)
        } catch {
            throw Self.mapNetwork(error)
        }
    }

    /// Like URLSession.download(for:) but never traps when a refused redirect leaves no file.
    private func fetchFile(_ req: URLRequest) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { cont in
            let task = session.downloadTask(with: req) { tmp, response, error in
                if let error { return cont.resume(throwing: error) }
                guard let tmp, let response else { return cont.resume(throwing: UpdateError.failed("the download failed.")) }
                // The system deletes `tmp` when this handler returns, so keep a copy.
                let keep = FileManager.default.temporaryDirectory.appendingPathComponent("dotclick-dl-\(UUID().uuidString)")
                do { try FileManager.default.moveItem(at: tmp, to: keep) } catch { return cont.resume(throwing: error) }
                cont.resume(returning: (keep, response))
            }
            task.resume()
        }
    }

    private func download(_ url: URL, to dest: URL, maxBytes: Int) async throws {
        guard URLRules.isAllowedAsset(url) else { throw UpdateError.badResponse("download address not allowed.") }
        let (tmp, response) = try await fetchFile(request(url, accept: "application/octet-stream", timeout: 30))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            try? FileManager.default.removeItem(at: tmp)
            throw UpdateError.failed("the download failed.")
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: tmp.path)[.size] as? Int) ?? Int.max
        guard size > 0, size <= maxBytes else {
            try? FileManager.default.removeItem(at: tmp)
            throw UpdateError.failed("the download has an unexpected size.")
        }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
    }

    /// Downloads, verifies and unpacks `release` into a new folder next to `currentApp` (same
    /// volume, so the swap can be atomic). Returns the verified new app bundle.
    public func prepare(_ release: Release, currentVersion: String, currentApp: URL) async throws -> URL {
        guard Version.isNewer(release.version, than: currentVersion) else { throw UpdateError.wrongApp("not newer") }
        let fm = FileManager.default
        try Self.checkTarget(currentApp)
        let work: URL
        do {
            // Same volume as the app, so the final swap is a rename.
            work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: currentApp, create: true)
        } catch {
            throw UpdateError.notWritable(currentApp.deletingLastPathComponent().path)
        }
        do {
            let zipName = "\(UpdateConfig.appName)-\(release.version).zip"
            let zip = work.appendingPathComponent(zipName)
            let sumFile = work.appendingPathComponent(zipName + ".sha256")
            do {
                try await download(release.checksum, to: sumFile, maxBytes: 4096)
                try await download(release.zip, to: zip, maxBytes: UpdateConfig.maxZipBytes)
            } catch {
                throw Self.mapNetwork(error)
            }
            let text = (try? String(contentsOf: sumFile, encoding: .utf8)) ?? ""
            guard let want = Checksum.expected(in: text, for: zipName),
                  try Checksum.sha256Hex(of: zip) == want else { throw UpdateError.checksumMismatch }

            let out = work.appendingPathComponent("unpacked")
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
            let items = try fm.contentsOfDirectory(atPath: out.path).filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            guard items == ["\(UpdateConfig.appName).app"] else { throw UpdateError.wrongApp("unexpected contents") }
            let app = out.appendingPathComponent(items[0])
            try Self.verifyBundle(app, version: release.version, currentVersion: currentVersion, requirement: requirement)
            return app
        } catch {
            try? fm.removeItem(at: work)
            throw error
        }
    }

    /// Bundle id, version and a valid code signature (ad-hoc is fine; any tampering is not).
    public static func verifyBundle(_ app: URL, version: String, currentVersion: String,
                                    requirement: String? = UpdateConfig.signingRequirement) throws {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: app.path, isDirectory: &isDir), isDir.boolValue,
              (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
            throw UpdateError.wrongApp("no app bundle")
        }
        let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard plist?["CFBundleIdentifier"] as? String == UpdateConfig.bundleID else { throw UpdateError.wrongApp("bundle id") }
        guard let v = plist?["CFBundleShortVersionString"] as? String, Version.parse(v) != nil,
              !Version.isNewer(v, than: version), !Version.isNewer(version, than: v),
              Version.isNewer(v, than: currentVersion) else { throw UpdateError.wrongApp("version") }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError.wrongApp("signature")
        }
        var req: SecRequirement?
        if let requirement {
            guard SecRequirementCreateWithString(requirement as CFString, [], &req) == errSecSuccess else {
                throw UpdateError.wrongApp("signature")
            }
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, req) == errSecSuccess else { throw UpdateError.wrongApp("signature") }
    }

    /// The app being replaced must itself be a Dotclick bundle, never some other folder.
    public static func checkTarget(_ currentApp: URL) throws {
        if currentApp.path.contains("/AppTranslocation/") { throw UpdateError.translocated }
        let plist = NSDictionary(contentsOf: currentApp.appendingPathComponent("Contents/Info.plist"))
        guard currentApp.pathExtension == "app", plist?["CFBundleIdentifier"] as? String == UpdateConfig.bundleID else {
            throw UpdateError.wrongApp("this copy is not an installed Dotclick app")
        }
    }

    /// Swaps `newApp` in for `currentApp`. The running copy keeps running until it relaunches.
    public static func install(_ newApp: URL, over currentApp: URL) throws {
        let fm = FileManager.default
        try checkTarget(currentApp)
        let folder = currentApp.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: folder.path), fm.isWritableFile(atPath: currentApp.path) else {
            throw UpdateError.notWritable(folder.path)
        }
        do {
            _ = try fm.replaceItemAt(currentApp, withItemAt: newApp, backupItemName: nil, options: [])
        } catch {
            throw UpdateError.failed(error.localizedDescription)
        }
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError.wrongApp("could not unpack") }
    }
}

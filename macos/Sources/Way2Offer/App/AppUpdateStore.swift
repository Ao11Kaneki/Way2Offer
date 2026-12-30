import Foundation
import SwiftUI

struct AppUpdateInfo: Codable, Equatable, Sendable {
    let currentVersion: String
    let latestVersion: String
    let hasUpdate: Bool
    let releaseURL: String
    let dmgDownloadURL: String?
    let releaseNotes: String?
    let publishedAt: String?
    let checkedAt: Date
}

enum AppVersion {
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let idx = s.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            s = String(s[..<idx])
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let lp = parts(lhs)
        let rp = parts(rhs)
        let count = max(lp.count, rp.count)
        for i in 0..<count {
            let a = i < lp.count ? lp[i] : 0
            let b = i < rp.count ? rp[i] : 0
            if a < b { return .orderedAscending }
            if a > b { return .orderedDescending }
        }
        return .orderedSame
    }

    private static func parts(_ raw: String) -> [Int] {
        let clean = normalize(raw)
        guard !clean.isEmpty else { return [] }
        var out: [Int] = []
        for seg in clean.split(separator: ".") {
            guard let val = Int(seg.trimmingCharacters(in: .whitespaces)) else { break }
            out.append(val)
        }
        return out
    }
}

extension SyncStatusDTO {
    private static let alertStates: Set<String> = [
        "auth_required", "epoch_mismatch", "upgrade_required", "quota_exceeded"
    ]

    var attentionCount: Int {
        guard enabled else { return 0 }
        var count = max(0, conflictCount)
        if Self.alertStates.contains(state) { count += 1 }
        if pendingVerification == true || state == "pending_verification" { count += 1 }
        return count
    }
}

private struct GitHubReleaseAssetDTO: Decodable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

private struct GitHubReleaseDTO: Decodable {
    let tagName: String
    let htmlURL: String?
    let body: String?
    let draft: Bool?
    let prerelease: Bool?
    let publishedAt: String?
    let assets: [GitHubReleaseAssetDTO]?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body, draft, prerelease, assets
        case publishedAt = "published_at"
    }
}

private struct GitHubWebReleaseDTO: Decodable {
    let tagName: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
    }
}

private struct WebFallbackHTTPError: Error {
    let statusCode: Int
}

@MainActor
final class AppUpdateStore: ObservableObject {
    typealias ReleaseFetcher = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    nonisolated static let defaultReleaseURL = URL(string: "https://api.github.com/repos/Ao11Kaneki/Way2Offer/releases/latest")!
    nonisolated static let defaultWebReleaseURL = URL(string: "https://github.com/Ao11Kaneki/Way2Offer/releases/latest")!
    nonisolated static let fallbackReleasesPage = "https://github.com/Ao11Kaneki/Way2Offer/releases/latest"

    private static let keyETag = "way2offer.update.etag"
    private static let keyCachedInfo = "way2offer.update.cached"
    private static let keyLastCheck = "way2offer.update.lastCheckAt"
    private static let keyDismissedPopup = "way2offer.update.dismissedPopupVersion"
    private static let keyIgnoredVersion = "way2offer.update.ignoredVersion"
    private static let keySuppressPopup = "way2offer.update.suppressPopup"
    private static let autoCheckInterval: TimeInterval = 6 * 3600

    let currentVersion: String
    private let preferences: UserDefaults
    private let endpoint: URL
    private let fallbackEndpoint: URL
    private let fetcher: ReleaseFetcher

    @Published private(set) var info: AppUpdateInfo?
    @Published private(set) var checking = false
    @Published var showModal = false
    @Published private(set) var dismissedPopupVersion: String
    @Published private(set) var ignoredVersion: String
    @Published var suppressPopup: Bool {
        didSet {
            preferences.set(suppressPopup, forKey: Self.keySuppressPopup)
        }
    }

    init(
        currentVersion: String = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.5.0",
        preferences: UserDefaults = .standard,
        endpoint: URL = AppUpdateStore.defaultReleaseURL,
        fallbackEndpoint: URL = AppUpdateStore.defaultWebReleaseURL,
        fetcher: ReleaseFetcher? = nil
    ) {
        self.currentVersion = AppVersion.normalize(currentVersion)
        self.preferences = preferences
        self.endpoint = endpoint
        self.fallbackEndpoint = fallbackEndpoint
        self.fetcher = fetcher ?? { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, http)
        }
        self.dismissedPopupVersion = preferences.string(forKey: Self.keyDismissedPopup) ?? ""
        self.ignoredVersion = preferences.string(forKey: Self.keyIgnoredVersion) ?? ""
        self.suppressPopup = preferences.bool(forKey: Self.keySuppressPopup)
        if let raw = preferences.data(forKey: Self.keyCachedInfo),
           let cached = try? JSONDecoder().decode(AppUpdateInfo.self, from: raw) {
            let hasUpdate = AppVersion.compare(self.currentVersion, cached.latestVersion) == .orderedAscending
            self.info = AppUpdateInfo(
                currentVersion: self.currentVersion,
                latestVersion: cached.latestVersion,
                hasUpdate: hasUpdate,
                releaseURL: cached.releaseURL,
                dmgDownloadURL: cached.dmgDownloadURL,
                releaseNotes: cached.releaseNotes,
                publishedAt: cached.publishedAt,
                checkedAt: cached.checkedAt
            )
        }
    }

    var hasUpdate: Bool {
        guard let info else { return false }
        return info.hasUpdate && AppVersion.compare(currentVersion, info.latestVersion) == .orderedAscending
    }

    var hasBadge: Bool {
        guard hasUpdate, let latest = info?.latestVersion else { return false }
        return ignoredVersion != latest
    }

    var shouldAutoPrompt: Bool {
        guard hasUpdate, !suppressPopup, let latest = info?.latestVersion else { return false }
        return dismissedPopupVersion != latest && ignoredVersion != latest
    }

    func dismissPopup() {
        if let latest = info?.latestVersion, !latest.isEmpty {
            dismissedPopupVersion = latest
            preferences.set(latest, forKey: Self.keyDismissedPopup)
        }
        showModal = false
    }

    func ignoreCurrentUpdate() {
        if let latest = info?.latestVersion, !latest.isEmpty {
            ignoredVersion = latest
            dismissedPopupVersion = latest
            preferences.set(latest, forKey: Self.keyIgnoredVersion)
            preferences.set(latest, forKey: Self.keyDismissedPopup)
        }
        showModal = false
    }

    @discardableResult
    func checkForUpdates(manual: Bool, language: AppLanguage = .chinese) async -> (ok: Bool, message: String?) {
        guard !checking else { return (true, nil) }
        if !manual {
            let lastCheck = preferences.double(forKey: Self.keyLastCheck)
            if lastCheck > 0, info != nil, Date().timeIntervalSince1970 - lastCheck < Self.autoCheckInterval {
                return (true, nil)
            }
        }

        checking = true
        defer { checking = false }

        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 5
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Way2Offer-macOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        if let etag = preferences.string(forKey: Self.keyETag), !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let now = Date()
        var shouldFallback = false

        do {
            let (data, response) = try await fetcher(request)
            if response.statusCode == 304, let cached = info {
                let refreshed = AppUpdateInfo(
                    currentVersion: currentVersion,
                    latestVersion: cached.latestVersion,
                    hasUpdate: AppVersion.compare(currentVersion, cached.latestVersion) == .orderedAscending,
                    releaseURL: cached.releaseURL,
                    dmgDownloadURL: cached.dmgDownloadURL,
                    releaseNotes: cached.releaseNotes,
                    publishedAt: cached.publishedAt,
                    checkedAt: now
                )
                return finishCheck(refreshed, checkedAt: now, manual: manual, language: language)
            }

            if response.statusCode == 404 {
                return finishCheck(upToDateInfo(checkedAt: now), checkedAt: now, manual: manual, language: language)
            }

            if response.statusCode == 200 {
                let dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
                let latest = AppVersion.normalize(dto.tagName)
                let isValidRelease = dto.draft != true && dto.prerelease != true && !latest.isEmpty
                let effectiveLatest = isValidRelease ? latest : currentVersion
                let dmgURL = dto.assets?.first(where: { $0.name.lowercased().hasSuffix(".dmg") })?.browserDownloadURL
                let releaseURL = (dto.htmlURL?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? Self.fallbackReleasesPage
                let notes = dto.body?.trimmingCharacters(in: .whitespacesAndNewlines)

                let parsed = AppUpdateInfo(
                    currentVersion: currentVersion,
                    latestVersion: effectiveLatest,
                    hasUpdate: isValidRelease && AppVersion.compare(currentVersion, effectiveLatest) == .orderedAscending,
                    releaseURL: releaseURL,
                    dmgDownloadURL: dmgURL,
                    releaseNotes: (notes?.isEmpty == false) ? notes : nil,
                    publishedAt: dto.publishedAt,
                    checkedAt: now
                )

                if let etag = response.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
                    preferences.set(etag, forKey: Self.keyETag)
                }
                return finishCheck(parsed, checkedAt: now, manual: manual, language: language)
            }

            if response.statusCode == 403 || response.statusCode == 429 || response.statusCode >= 500 {
                shouldFallback = true
            } else {
                if manual {
                    return (false, language.text("检查更新失败（HTTP \(response.statusCode)）", "Update check failed (HTTP \(response.statusCode))"))
                }
                return (false, nil)
            }
        } catch {
            shouldFallback = true
        }

        if shouldFallback {
            do {
                let fallbackInfo = try await fetchFromWebFallback(now: now)
                return finishCheck(fallbackInfo, checkedAt: now, manual: manual, language: language)
            } catch let httpErr as WebFallbackHTTPError {
                if manual {
                    return (false, language.text("检查更新失败（HTTP \(httpErr.statusCode)）", "Update check failed (HTTP \(httpErr.statusCode))"))
                }
                return (false, nil)
            } catch {
                if manual {
                    return (false, language.text("无法连接 GitHub 检查更新", "Could not reach GitHub"))
                }
                return (false, nil)
            }
        }
        return (false, nil)
    }

    private func fetchFromWebFallback(now: Date) async throws -> AppUpdateInfo {
        var req = URLRequest(url: fallbackEndpoint)
        req.timeoutInterval = 5
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Way2Offer-macOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await fetcher(req)
        if response.statusCode == 404 {
            return upToDateInfo(checkedAt: now)
        }
        guard (200...399).contains(response.statusCode) else {
            throw WebFallbackHTTPError(statusCode: response.statusCode)
        }

        guard let extracted = Self.extractWebReleaseTag(data: data, response: response) else {
            if Self.pointsToEmptyReleasesList(response: response) {
                return upToDateInfo(checkedAt: now)
            }
            throw URLError(.cannotParseResponse)
        }

        let latest = AppVersion.normalize(extracted.rawTag)
        guard !latest.isEmpty else { return upToDateInfo(checkedAt: now) }

        let reuseCachedDetails = info?.latestVersion == latest
        if !reuseCachedDetails {
            preferences.removeObject(forKey: Self.keyETag)
        }
        return AppUpdateInfo(
            currentVersion: currentVersion,
            latestVersion: latest,
            hasUpdate: AppVersion.compare(currentVersion, latest) == .orderedAscending,
            releaseURL: extracted.releaseURL,
            dmgDownloadURL: reuseCachedDetails ? info?.dmgDownloadURL : nil,
            releaseNotes: reuseCachedDetails ? info?.releaseNotes : nil,
            publishedAt: reuseCachedDetails ? info?.publishedAt : nil,
            checkedAt: now
        )
    }

    private static func extractWebReleaseTag(data: Data, response: HTTPURLResponse) -> (rawTag: String, releaseURL: String)? {
        let candidateURLs = [
            response.value(forHTTPHeaderField: "Location"),
            response.url?.absoluteString
        ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        var rawTag: String?
        if let dto = try? JSONDecoder().decode(GitHubWebReleaseDTO.self, from: data),
           let tag = dto.tagName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tag.isEmpty {
            rawTag = tag
        }

        var tagURL: String?
        for urlStr in candidateURLs {
            if let range = urlStr.range(of: "/releases/tag/") {
                let tail = urlStr[range.upperBound...]
                let seg = tail.split(whereSeparator: { $0 == "/" || $0 == "?" || $0 == "#" }).first.map(String.init)
                if rawTag == nil, let seg, !seg.isEmpty {
                    rawTag = seg.removingPercentEncoding ?? seg
                }
                tagURL = urlStr.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init)
                break
            }
        }

        guard let tag = rawTag, !tag.isEmpty else { return nil }
        let finalURL = tagURL ?? "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/\(tag)"
        return (tag, finalURL)
    }

    private static func pointsToEmptyReleasesList(response: HTTPURLResponse) -> Bool {
        let paths = [response.value(forHTTPHeaderField: "Location"), response.url?.path].compactMap { $0 }
        return paths.contains { $0.hasSuffix("/releases") || $0.hasSuffix("/releases/") }
    }

    private func upToDateInfo(checkedAt: Date) -> AppUpdateInfo {
        AppUpdateInfo(
            currentVersion: currentVersion,
            latestVersion: currentVersion,
            hasUpdate: false,
            releaseURL: "https://github.com/Ao11Kaneki/Way2Offer/releases",
            dmgDownloadURL: nil,
            releaseNotes: nil,
            publishedAt: nil,
            checkedAt: checkedAt
        )
    }

    private func finishCheck(_ parsed: AppUpdateInfo, checkedAt: Date, manual: Bool, language: AppLanguage) -> (ok: Bool, message: String?) {
        persist(parsed, checkedAt: checkedAt)
        if manual {
            if parsed.hasUpdate {
                showModal = true
                return (true, nil)
            }
            return (true, language.text("已是最新版本", "Already up to date"))
        }
        return (true, nil)
    }

    private func persist(_ info: AppUpdateInfo, checkedAt: Date) {
        self.info = info
        preferences.set(checkedAt.timeIntervalSince1970, forKey: Self.keyLastCheck)
        if let encoded = try? JSONEncoder().encode(info) {
            preferences.set(encoded, forKey: Self.keyCachedInfo)
        }
    }
}

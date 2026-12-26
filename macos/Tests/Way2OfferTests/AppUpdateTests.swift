import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct AppUpdateTests {
    private func freshDefaults() -> (UserDefaults, String) {
        let suite = "AppUpdateTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    @Test func semverComparisonHandlesMultiDigitSegmentsAndPrefixes() {
        #expect(AppVersion.compare("1.4.1", "1.4.2") == .orderedAscending)
        #expect(AppVersion.compare("1.4.2", "1.4.10") == .orderedAscending)
        #expect(AppVersion.compare("v1.4.2", "1.4.2") == .orderedSame)
        #expect(AppVersion.compare("1.4", "1.4.0") == .orderedSame)
        #expect(AppVersion.compare("2.0", "1.9.9") == .orderedDescending)
    }

    @Test func syncAttentionCountsConflictsAndAlertStates() {
        let healthy = SyncStatusDTO(
            state: "synced", enabled: true, paused: false, autoSync: true,
            provider: "webdav", remoteSummary: nil, repoID: nil, epoch: 1,
            deviceID: nil, deviceName: nil, hasPassword: true, hasPassphrase: true,
            lastCheckAtMs: nil, lastSuccessAtMs: nil, pendingCount: 0, conflictCount: 0,
            pendingVerification: false, degradedMode: nil, backoffUntilMs: nil,
            activeSnapshotID: nil, lastSnapshotAtMs: nil, errorCode: nil, lastError: nil, scopeNotice: ""
        )
        #expect(healthy.attentionCount == 0)

        let conflictsOnly = SyncStatusDTO(
            state: "conflict", enabled: true, paused: false, autoSync: true,
            provider: "webdav", remoteSummary: nil, repoID: nil, epoch: 1,
            deviceID: nil, deviceName: nil, hasPassword: true, hasPassphrase: true,
            lastCheckAtMs: nil, lastSuccessAtMs: nil, pendingCount: 0, conflictCount: 3,
            pendingVerification: false, degradedMode: nil, backoffUntilMs: nil,
            activeSnapshotID: nil, lastSnapshotAtMs: nil, errorCode: nil, lastError: nil, scopeNotice: ""
        )
        #expect(conflictsOnly.attentionCount == 3)

        let authPlusPending = SyncStatusDTO(
            state: "auth_required", enabled: true, paused: false, autoSync: true,
            provider: "webdav", remoteSummary: nil, repoID: nil, epoch: 1,
            deviceID: nil, deviceName: nil, hasPassword: true, hasPassphrase: true,
            lastCheckAtMs: nil, lastSuccessAtMs: nil, pendingCount: 0, conflictCount: 1,
            pendingVerification: true, degradedMode: nil, backoffUntilMs: nil,
            activeSnapshotID: nil, lastSnapshotAtMs: nil, errorCode: nil, lastError: nil, scopeNotice: ""
        )
        #expect(authPlusPending.attentionCount == 3)
        #expect(SyncStatusDTO.disconnected.attentionCount == 0)
    }

    @Test func dismissPopupKeepsBadgeAndSuppressPreventsFuturePopups() async throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let payload = Data("""
        {
          "tag_name": "v1.4.2",
          "html_url": "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/v1.4.2",
          "body": "测试更新",
          "assets": [{"name": "Way2Offer-1.4.2.dmg", "browser_download_url": "https://example.com/Way2Offer-1.4.2.dmg"}]
        }
        """.utf8)
        let response = HTTPURLResponse(
            url: AppUpdateStore.defaultReleaseURL,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["ETag": "\"v1.4.2\""]
        )!
        let store = AppUpdateStore(currentVersion: "1.4.1", preferences: defaults) { _ in
            (payload, response)
        }

        _ = await store.checkForUpdates(manual: false)
        #expect(store.hasUpdate)
        #expect(store.hasBadge)
        #expect(store.shouldAutoPrompt)
        #expect(store.info?.dmgDownloadURL == "https://example.com/Way2Offer-1.4.2.dmg")

        // Dismissing popup stops auto-popup for 1.4.2 but preserves the Settings badge
        store.dismissPopup()
        #expect(!store.shouldAutoPrompt)
        #expect(store.hasBadge)

        // Ignoring 1.4.2 clears the Settings badge too
        store.ignoreCurrentUpdate()
        #expect(!store.hasBadge)

        // A newer release 1.4.3 re-enables badge; suppressPopup keeps auto-popup off
        let payload2 = Data("""
        {"tag_name": "v1.4.3", "html_url": "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/v1.4.3"}
        """.utf8)
        let store2 = AppUpdateStore(currentVersion: "1.4.1", preferences: defaults) { _ in
            (payload2, response)
        }
        store2.suppressPopup = true
        _ = await store2.checkForUpdates(manual: true)
        #expect(store2.hasBadge)
        #expect(!store2.shouldAutoPrompt)
    }

    @Test func fallsBackToWebReleaseWhenAPIRateLimited() async throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let apiRateLimit = HTTPURLResponse(
            url: AppUpdateStore.defaultReleaseURL,
            statusCode: 403,
            httpVersion: nil,
            headerFields: ["X-RateLimit-Remaining": "0"]
        )!
        let webFinalURL = URL(string: "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/v1.4.2")!
        let webOK = HTTPURLResponse(
            url: webFinalURL,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!

        let store = AppUpdateStore(currentVersion: "1.4.1", preferences: defaults) { req in
            if req.url == AppUpdateStore.defaultReleaseURL {
                return (Data(#"{"message":"API rate limit exceeded"}"#.utf8), apiRateLimit)
            }
            return (Data(#"{"id":1,"tag_name":"v1.4.2"}"#.utf8), webOK)
        }

        let res = await store.checkForUpdates(manual: true)
        #expect(res.ok)
        #expect(store.hasUpdate)
        #expect(store.showModal)
        #expect(store.info?.latestVersion == "1.4.2")
        #expect(store.info?.releaseURL == "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/v1.4.2")

        // HTML-only fallback (no JSON body) still parses version from redirected tag URL
        let htmlURL = URL(string: "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/v1.4.3")!
        let htmlOK = HTTPURLResponse(url: htmlURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let storeHTML = AppUpdateStore(currentVersion: "1.4.3", preferences: defaults) { req in
            if req.url == AppUpdateStore.defaultReleaseURL {
                return (Data(), apiRateLimit)
            }
            return (Data("<html>release</html>".utf8), htmlOK)
        }
        let res2 = await storeHTML.checkForUpdates(manual: true)
        #expect(res2.ok)
        #expect(!storeHTML.hasUpdate)
        #expect(res2.message == "已是最新版本")
    }
}

import Foundation
import Testing
@testable import Way2Offer

private final class CountingRepository: WorkspaceRepository {
    var writes = 0
    func load(from url: URL) throws -> WorkspaceData? { nil }
    func write(_ data: WorkspaceData, to url: URL) throws { writes += 1 }
}

@MainActor
struct WorkspaceRepositoryTests {
    @Test func unchangedWorkspaceDoesNotWriteAgain() {
        let repository = CountingRepository()
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-dailyquota.json"), preferences: nil, repository: repository)
        store.save()
        #expect(repository.writes == 1)
        store.save()
        store.setLanguage(.chinese)
        #expect(repository.writes == 1)
        store.setLanguage(.english)
        #expect(repository.writes == 2)
        store.advanceDay(to: Date())
        #expect(repository.writes == 2)
    }
}

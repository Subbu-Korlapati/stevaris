import XCTest
@testable import Stevaris

/// Each test uses its own `service` string (rather than `.shared`) so these
/// tests never read/clobber a real device session and can't leak state
/// between test runs/methods.
final class KeychainStoreTests: XCTestCase {
    private func makeStore() -> KeychainStore {
        KeychainStore(service: "com.stevaris.app.tests.\(UUID().uuidString)")
    }

    func testLoadReturnsNilWhenNothingSaved() {
        let store = makeStore()
        XCTAssertNil(store.load(StoredSession.self))
    }

    func testSaveThenLoadRoundTripsTheSameSession() throws {
        let store = makeStore()
        let session = StoredSession(accessToken: "access-123", refreshToken: "refresh-456")
        try store.save(session)

        let loaded = store.load(StoredSession.self)
        XCTAssertEqual(loaded, session)
    }

    func testSavingTwiceOverwritesRatherThanFailing() throws {
        let store = makeStore()
        try store.save(StoredSession(accessToken: "first", refreshToken: "first-refresh"))
        try store.save(StoredSession(accessToken: "second", refreshToken: "second-refresh"))

        let loaded = store.load(StoredSession.self)
        XCTAssertEqual(loaded?.accessToken, "second")
        XCTAssertEqual(loaded?.refreshToken, "second-refresh")
    }

    func testClearRemovesTheStoredSession() throws {
        let store = makeStore()
        try store.save(StoredSession(accessToken: "a", refreshToken: "r"))
        XCTAssertNotNil(store.load(StoredSession.self))

        store.clear()

        XCTAssertNil(store.load(StoredSession.self))
    }

    func testClearOnAnEmptyStoreIsANoOp() {
        let store = makeStore()
        store.clear() // must not throw/crash
        XCTAssertNil(store.load(StoredSession.self))
    }

    func testDifferentServicesDoNotShareStorage() throws {
        let storeA = makeStore()
        let storeB = makeStore()
        try storeA.save(StoredSession(accessToken: "a-token", refreshToken: "a-refresh"))

        XCTAssertNil(storeB.load(StoredSession.self))
        XCTAssertEqual(storeA.load(StoredSession.self)?.accessToken, "a-token")
    }
}

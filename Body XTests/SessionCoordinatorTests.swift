import Foundation
import Testing
@testable import Body_X

private actor FakeAuthProvider: AuthProvider {
    private var restored: AccountInfo?
    private var next: AccountInfo?
    private var delayNanoseconds: UInt64 = 0
    private(set) var signOutCount = 0
    private var continuation: AsyncStream<AccountInfo?>.Continuation?

    init(restored: AccountInfo? = nil) { self.restored = restored }

    func setNext(_ account: AccountInfo, delayNanoseconds: UInt64 = 0) {
        next = account
        self.delayNanoseconds = delayNanoseconds
    }

    func restoredAccount() async -> AccountInfo? { restored }

    func signIn(email: String, password: String) async throws -> AccountInfo {
        try await respond()
    }
    func createAccount(email: String, password: String) async throws -> AccountInfo {
        try await respond()
    }
    func signInWithOAuth(provider: String, redirectURL: URL,
                         authenticate: @MainActor (URL) async throws -> URL) async throws -> AccountInfo {
        throw AccountError.unknown
    }
    func accessToken() async throws -> String { "token" }
    func deleteAccount() async throws {}
    func signInWithApple(idToken: String, nonce: String) async throws -> AccountInfo {
        try await respond()
    }
    func sendPasswordReset(email: String) async throws {}
    func signOut() async throws { signOutCount += 1 }

    nonisolated func accountChanges() -> AsyncStream<AccountInfo?> {
        AsyncStream { _ in }
    }

    private func respond() async throws -> AccountInfo {
        if delayNanoseconds > 0 { try await Task.sleep(nanoseconds: delayNanoseconds) }
        guard let next else { throw AccountError.invalidCredentials }
        return next
    }
}

private func account(_ uid: String) -> AccountInfo {
    AccountInfo(uid: uid, email: "\(uid)@example.test", providers: ["email"], isEmailVerified: true)
}

@MainActor
@Suite("Session et isolation des comptes")
struct SessionCoordinatorTests {
    @Test("Sans compte, l'état est déconnecté et le journal reste utilisable")
    func startsSignedOut() async {
        let coordinator = SessionCoordinator(provider: FakeAuthProvider(), linkStore: MemoryAccountLinkStore())
        await coordinator.start()
        #expect(coordinator.state == .signedOut)
    }

    @Test("Première connexion : rattachement demandé, puis confirmé")
    func firstSignInRequiresConfirmation() async throws {
        let provider = FakeAuthProvider()
        await provider.setNext(account("A"))
        let store = MemoryAccountLinkStore()
        let coordinator = SessionCoordinator(provider: provider, linkStore: store)
        await coordinator.start()

        try await coordinator.signIn(email: "a@example.test", password: "x")
        #expect(coordinator.state == .pendingLink(account("A")))
        #expect(coordinator.state.account == nil)
        #expect(store.linkedUID() == nil)

        try coordinator.confirmLink()
        #expect(coordinator.state == .signedIn(account("A")))
        #expect(store.linkedUID() == "A")
    }

    @Test("Refuser le rattachement déconnecte sans lier")
    func cancelLink() async throws {
        let provider = FakeAuthProvider()
        await provider.setNext(account("A"))
        let store = MemoryAccountLinkStore()
        let coordinator = SessionCoordinator(provider: provider, linkStore: store)
        await coordinator.start()
        try await coordinator.signIn(email: "a@example.test", password: "x")

        await coordinator.cancelLink()
        #expect(coordinator.state == .signedOut)
        #expect(store.linkedUID() == nil)
    }

    @Test("Un autre compte ne peut pas se connecter sur un journal déjà lié")
    func otherAccountRefused() async throws {
        let provider = FakeAuthProvider()
        await provider.setNext(account("B"))
        let store = MemoryAccountLinkStore(uid: "A")
        let coordinator = SessionCoordinator(provider: provider, linkStore: store)
        await coordinator.start()

        await #expect(throws: AccountError.journalLinkedToAnotherAccount) {
            try await coordinator.signIn(email: "b@example.test", password: "x")
        }
        #expect(coordinator.state == .signedOut)
        #expect(store.linkedUID() == "A")
        #expect(await provider.signOutCount == 1)
    }

    @Test("Session restaurée d'un autre compte que le journal : jamais connectée")
    func restoredMismatch() async {
        let provider = FakeAuthProvider(restored: account("B"))
        let coordinator = SessionCoordinator(provider: provider, linkStore: MemoryAccountLinkStore(uid: "A"))
        await coordinator.start()
        #expect(coordinator.state == .signedOut)
    }

    @Test("Session restaurée du bon compte : connectée immédiatement")
    func restoredMatch() async {
        let provider = FakeAuthProvider(restored: account("A"))
        let coordinator = SessionCoordinator(provider: provider, linkStore: MemoryAccountLinkStore(uid: "A"))
        await coordinator.start()
        #expect(coordinator.state == .signedIn(account("A")))
    }

    @Test("Chaque changement de session incrémente la génération")
    func generationChanges() async throws {
        let provider = FakeAuthProvider(restored: account("A"))
        let coordinator = SessionCoordinator(provider: provider, linkStore: MemoryAccountLinkStore(uid: "A"))
        await coordinator.start()
        let before = coordinator.generation
        try await coordinator.signOut()
        #expect(coordinator.generation == before + 1)
        #expect(coordinator.state == .signedOut)
    }

    @Test("Une réponse réseau tardive après un changement de session est ignorée")
    func lateResponseIgnored() async throws {
        let provider = FakeAuthProvider(restored: account("A"))
        let store = MemoryAccountLinkStore(uid: "A")
        let coordinator = SessionCoordinator(provider: provider, linkStore: store)
        await coordinator.start()
        await provider.setNext(account("A"), delayNanoseconds: 200_000_000)

        let pending = Task { try await coordinator.signIn(email: "a@example.test", password: "x") }
        try await Task.sleep(nanoseconds: 50_000_000)
        try await coordinator.signOut()   // la session change pendant l'attente

        await #expect(throws: AccountError.cancelled) { try await pending.value }
        #expect(coordinator.state == .signedOut)
    }
}

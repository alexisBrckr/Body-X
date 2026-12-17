import Testing
@testable import Body_X

@Suite("Sign in with Apple : nonce")
struct AppleNonceTests {
    @Test("SHA-256 connu")
    func knownHash() {
        #expect(AppleNonce.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("Nonce aléatoire : longueur correcte et jamais identique")
    func randomNonce() {
        let first = AppleNonce.random()
        let second = AppleNonce.random()
        #expect(first.count == 32)
        #expect(first != second)
    }
}

import Foundation
import FirebaseFirestore
import Testing
@testable import Body_X

struct SyncServiceErrorTests {
    @Test("Transient Firestore failures are reported as network errors")
    func transientFailures() {
        let unavailable = NSError(
            domain: FirestoreErrorDomain,
            code: FirestoreErrorCode.unavailable.rawValue
        )
        let deadline = NSError(
            domain: FirestoreErrorDomain,
            code: FirestoreErrorCode.deadlineExceeded.rawValue
        )

        #expect(FirebaseEncryptedSyncService.map(unavailable) == .network)
        #expect(FirebaseEncryptedSyncService.map(deadline) == .network)
    }

    @Test("Firestore authentication and permission failures are not reported as offline")
    func authorizationFailures() {
        let unauthenticated = NSError(
            domain: FirestoreErrorDomain,
            code: FirestoreErrorCode.unauthenticated.rawValue
        )
        let permissionDenied = NSError(
            domain: FirestoreErrorDomain,
            code: FirestoreErrorCode.permissionDenied.rawValue
        )

        #expect(FirebaseEncryptedSyncService.map(unauthenticated) == .unauthenticated)
        #expect(FirebaseEncryptedSyncService.map(permissionDenied) == .permissionDenied)
    }

    @Test("Unrelated failures are not reported as offline")
    func unrelatedFailure() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError)

        #expect(FirebaseEncryptedSyncService.map(error) == .operationFailed)
    }
}

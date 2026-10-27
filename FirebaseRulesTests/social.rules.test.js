import assert from "node:assert/strict";
import { after, before, beforeEach, test } from "node:test";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment
} from "@firebase/rules-unit-testing";
import { readFile } from "node:fs/promises";
import {
  doc,
  collection,
  getDoc,
  getDocs,
  query,
  orderBy,
  startAt,
  endAt,
  serverTimestamp,
  setDoc,
  writeBatch
} from "firebase/firestore";

const projectId = "demo-body-x-social-rules";
let environment;

before(async () => {
  environment = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: await readFile(new URL("../firestore.rules", import.meta.url), "utf8")
    }
  });
});

beforeEach(async () => {
  await environment.clearFirestore();
});

after(async () => {
  await environment.cleanup();
});

function socialProfile(uid, username) {
  return {
    uid,
    displayName: uid,
    username,
    normalizedUsername: username,
    avatarEmoji: "",
    avatarColorHex: "#C084FC",
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    schemaVersion: 1,
    isPrivate: true,
    isSearchable: true
  };
}

function usernameDocument(uid, username) {
  return {
    uid,
    username,
    displayName: uid,
    avatarEmoji: "",
    avatarColorHex: "#C084FC",
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  };
}

async function createProfile(uid, username) {
  const database = environment.authenticatedContext(uid).firestore();
  const batch = writeBatch(database);
  batch.set(doc(database, "socialProfiles/" + uid), socialProfile(uid, username));
  batch.set(doc(database, "usernames/" + username), usernameDocument(uid, username));
  await assertSucceeds(batch.commit());
}

async function adminSet(path, data) {
  await environment.withSecurityRulesDisabled(async context => {
    await setDoc(doc(context.firestore(), path), data);
  });
}

function privacy(uid, enabled = {}) {
  return {
    ownerUID: uid,
    bodyCount: enabled.bodyCount ?? false,
    preliCount: enabled.preliCount ?? false,
    kissCount: enabled.kissCount ?? false,
    uniquePeopleCount: enabled.uniquePeopleCount ?? false,
    currentYearCount: enabled.currentYearCount ?? false,
    averageRating: enabled.averageRating ?? false,
    monthlyTrend: enabled.monthlyTrend ?? false,
    activityHeatmap: enabled.activityHeatmap ?? false,
    contextBreakdown: enabled.contextBreakdown ?? false,
    topCity: enabled.topCity ?? false,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  };
}

test("usernames are atomically unique and reserved names are refused", async () => {
  await createProfile("alice", "alice");

  const bob = environment.authenticatedContext("bob").firestore();
  const duplicate = writeBatch(bob);
  duplicate.set(doc(bob, "socialProfiles/bob"), socialProfile("bob", "alice"));
  duplicate.set(doc(bob, "usernames/alice"), usernameDocument("bob", "alice"));
  await assertFails(duplicate.commit());

  const reserved = writeBatch(bob);
  reserved.set(doc(bob, "socialProfiles/bob"), socialProfile("bob", "admin"));
  reserved.set(doc(bob, "usernames/admin"), usernameDocument("bob", "admin"));
  await assertFails(reserved.commit());
});

test("a follow must be requested and accepted by the target", async () => {
  await createProfile("alice", "alice");
  await createProfile("bob", "bobby");

  const alice = environment.authenticatedContext("alice").firestore();
  const bob = environment.authenticatedContext("bob").firestore();
  const followPath = "follows/alice_bob";

  await assertFails(setDoc(doc(alice, followPath), {
    followerUID: "alice",
    followingUID: "bob",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  }));

  await assertFails(setDoc(doc(alice, "followRequests/alice_bob"), {
    requesterUID: "alice",
    targetUID: "bob",
    state: "pending",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  }));

  await adminSet("followRequests/alice_bob", {
    requesterUID: "alice",
    targetUID: "bob",
    state: "pending",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });

  const acceptance = writeBatch(bob);
  acceptance.set(doc(bob, followPath), {
    followerUID: "alice",
    followingUID: "bob",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });
  acceptance.delete(doc(bob, "followRequests/alice_bob"));
  await assertSucceeds(acceptance.commit());
});

test("only an accepted follower can read explicitly enabled aggregates", async () => {
  await createProfile("alice", "alice");
  await createProfile("bob", "bobby");
  await createProfile("charlie", "charlie");

  const alice = environment.authenticatedContext("alice").firestore();
  const bob = environment.authenticatedContext("bob").firestore();
  const charlie = environment.authenticatedContext("charlie").firestore();

  await adminSet("followRequests/alice_bob", {
    requesterUID: "alice",
    targetUID: "bob",
    state: "pending",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });
  const acceptance = writeBatch(bob);
  acceptance.set(doc(bob, "follows/alice_bob"), {
    followerUID: "alice",
    followingUID: "bob",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });
  acceptance.delete(doc(bob, "followRequests/alice_bob"));
  await acceptance.commit();

  const publish = writeBatch(bob);
  publish.set(doc(bob, "statisticsPrivacy/bob"), privacy("bob", { bodyCount: true }));
  publish.set(doc(bob, "sharedStatistics/bob"), {
    ownerUID: "bob",
    bodyCount: 12,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  await assertSucceeds(publish.commit());

  await assertSucceeds(getDoc(doc(alice, "sharedStatistics/bob")));
  await assertFails(getDoc(doc(charlie, "sharedStatistics/bob")));

  const forbiddenField = writeBatch(bob);
  forbiddenField.set(doc(bob, "statisticsPrivacy/bob"), privacy("bob"));
  forbiddenField.set(doc(bob, "sharedStatistics/bob"), {
    ownerUID: "bob",
    bodyCount: 12,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  await assertFails(forbiddenField.commit());
});

test("blocking revokes profile, request, and aggregate access", async () => {
  await createProfile("alice", "alice");
  await createProfile("bob", "bobby");

  const alice = environment.authenticatedContext("alice").firestore();
  const bob = environment.authenticatedContext("bob").firestore();

  const publish = writeBatch(bob);
  publish.set(doc(bob, "statisticsPrivacy/bob"), privacy("bob", { bodyCount: true }));
  publish.set(doc(bob, "sharedStatistics/bob"), {
    ownerUID: "bob",
    bodyCount: 1,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  await publish.commit();

  await adminSet("blocks/bob_alice", {
    blockerUID: "bob",
    blockedUID: "alice",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });

  await assertFails(getDoc(doc(alice, "socialProfiles/bob")));
  await assertFails(getDoc(doc(alice, "sharedStatistics/bob")));
  await assertFails(setDoc(doc(alice, "followRequests/alice_bob"), {
    requesterUID: "alice",
    targetUID: "bob",
    state: "pending",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  }));
});

test("clients cannot forge counters, reports, blocks, or server policies", async () => {
  await createProfile("alice", "alice");
  const alice = environment.authenticatedContext("alice").firestore();

  await assertFails(setDoc(doc(alice, "socialCounters/alice"), {
    uid: "alice",
    followerCount: 999,
    followingCount: -1,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  }));
  await assertFails(setDoc(doc(alice, "reports/report-1"), {
    reporterUID: "alice",
    reportedUID: "bob",
    reason: "spam",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  }));
  await assertFails(setDoc(doc(alice, "blocks/alice_bob"), {
    blockerUID: "alice",
    blockedUID: "bob",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  }));
  await assertFails(setDoc(doc(alice, "serverRateLimits/alice_search"), {
    count: 0
  }));
});

test("profile search collections cannot be enumerated directly by clients", async () => {
  await createProfile("alice", "alice");
  const bob = environment.authenticatedContext("bob").firestore();
  const directSearch = query(
    collection(bob, "usernames"),
    orderBy("__name__"),
    startAt("al"),
    endAt("al\uf8ff")
  );
  await assertFails(getDocs(directSearch));
});

test("trusted counters are visible only to their owner and accepted followers", async () => {
  await createProfile("alice", "alice");
  await createProfile("bob", "bobby");
  await createProfile("charlie", "charlie");
  await adminSet("follows/bob_alice", {
    followerUID: "bob",
    followingUID: "alice",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });
  await adminSet("socialCounters/alice", {
    uid: "alice",
    followerCount: 1,
    followingCount: 0,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });

  const alice = environment.authenticatedContext("alice").firestore();
  const bob = environment.authenticatedContext("bob").firestore();
  const charlie = environment.authenticatedContext("charlie").firestore();
  await assertSucceeds(getDoc(doc(alice, "socialCounters/alice")));
  await assertSucceeds(getDoc(doc(bob, "socialCounters/alice")));
  await assertFails(getDoc(doc(charlie, "socialCounters/alice")));
});

test("two-account aggregate access is revoked on privacy change and block", async () => {
  await createProfile("alice", "alice");
  await createProfile("bob", "bobby");
  await adminSet("followRequests/bob_alice", {
    requesterUID: "bob",
    targetUID: "alice",
    state: "pending",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });

  const alice = environment.authenticatedContext("alice").firestore();
  const bob = environment.authenticatedContext("bob").firestore();
  const acceptance = writeBatch(alice);
  acceptance.set(doc(alice, "follows/bob_alice"), {
    followerUID: "bob",
    followingUID: "alice",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });
  acceptance.delete(doc(alice, "followRequests/bob_alice"));
  await assertSucceeds(acceptance.commit());

  const publish = writeBatch(alice);
  publish.set(doc(alice, "statisticsPrivacy/alice"), privacy("alice", { bodyCount: true }));
  publish.set(doc(alice, "sharedStatistics/alice"), {
    ownerUID: "alice",
    bodyCount: 7,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  await assertSucceeds(publish.commit());
  const visible = await assertSucceeds(getDoc(doc(bob, "sharedStatistics/alice")));
  assert.equal(visible.data().bodyCount, 7);
  assert.equal(visible.data().averageRating, undefined);

  const revoke = writeBatch(alice);
  revoke.set(doc(alice, "statisticsPrivacy/alice"), privacy("alice"));
  revoke.delete(doc(alice, "sharedStatistics/alice"));
  await assertSucceeds(revoke.commit());
  const revoked = await assertSucceeds(getDoc(doc(bob, "sharedStatistics/alice")));
  assert.equal(revoked.exists(), false);

  const republish = writeBatch(alice);
  republish.set(doc(alice, "statisticsPrivacy/alice"), privacy("alice", { bodyCount: true }));
  republish.set(doc(alice, "sharedStatistics/alice"), {
    ownerUID: "alice",
    bodyCount: 8,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  await assertSucceeds(republish.commit());
  await adminSet("blocks/alice_bob", {
    blockerUID: "alice",
    blockedUID: "bob",
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });
  await assertFails(getDoc(doc(bob, "sharedStatistics/alice")));
  await assertFails(getDoc(doc(bob, "privateSync/alice/records/" + "f".repeat(64))));
});

test("an account deletion state immediately revokes Firestore access", async () => {
  await createProfile("alice", "alice");
  await adminSet("accountDeletionStates/alice", {
    uid: "alice",
    requestID: "request-1",
    status: "running",
    updatedAt: serverTimestamp()
  });
  const alice = environment.authenticatedContext("alice").firestore();
  await assertFails(getDoc(doc(alice, "socialProfiles/alice")));
  await assertFails(getDoc(doc(alice, "accountProfiles/alice")));
});

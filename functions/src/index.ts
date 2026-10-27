import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { FieldValue, Timestamp, getFirestore } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { onDocumentWritten } from "firebase-functions/v2/firestore";

initializeApp();

const database = getFirestore();
const region = "europe-west1";
// App Check is enforced in every deployed environment. The local Functions
// emulator cannot mint or validate production App Check attestations.
const enforceAppCheck = process.env.FUNCTIONS_EMULATOR !== "true";
const pairID = (first: string, second: string) => `${first}_${second}`;

function authenticatedUID(auth: { uid: string } | undefined): string {
  if (!auth?.uid) {
    throw new HttpsError("unauthenticated", "authentication-required");
  }
  return auth.uid;
}

function requiredString(value: unknown, field: string, maximum: number): string {
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field}-required`);
  }
  const clean = value.trim().replace(/[\r\n\t]+/g, " ");
  if (clean.length === 0 || clean.length > maximum) {
    throw new HttpsError("invalid-argument", `${field}-invalid`);
  }
  return clean;
}

async function enforceRateLimit(
  uid: string,
  action: string,
  intervalSeconds: number,
  maximumInWindow: number
): Promise<void> {
  const reference = database.collection("serverRateLimits").doc(`${uid}_${action}`);
  const now = Timestamp.now();
  await database.runTransaction(async transaction => {
    const snapshot = await transaction.get(reference);
    const data = snapshot.data();
    const windowStart = data?.windowStart as Timestamp | undefined;
    const count = typeof data?.count === "number" ? data.count : 0;
    const elapsed = windowStart ? now.seconds - windowStart.seconds : intervalSeconds;

    if (elapsed < intervalSeconds && count >= maximumInWindow) {
      throw new HttpsError("resource-exhausted", "rate-limit");
    }

    transaction.set(reference, {
      uid,
      action,
      windowStart: elapsed >= intervalSeconds ? now : windowStart ?? now,
      count: elapsed >= intervalSeconds ? 1 : count + 1,
      expiresAt: Timestamp.fromMillis(now.toMillis() + 7 * 24 * 60 * 60 * 1000)
    });
  });
}

export const sendFollowRequest = onCall({ region, enforceAppCheck }, async request => {
  const requesterUID = authenticatedUID(request.auth);
  const targetUID = requiredString(request.data?.targetUID, "targetUID", 128);
  if (requesterUID === targetUID) {
    throw new HttpsError("invalid-argument", "cannot-follow-self");
  }

  await enforceRateLimit(requesterUID, "follow-request", 60 * 60, 20);
  const requestReference = database.collection("followRequests")
    .doc(pairID(requesterUID, targetUID));
  const relationshipReference = database.collection("follows")
    .doc(pairID(requesterUID, targetUID));
  const outgoingBlock = database.collection("blocks")
    .doc(pairID(requesterUID, targetUID));
  const incomingBlock = database.collection("blocks")
    .doc(pairID(targetUID, requesterUID));
  const cooldownReference = database.collection("followCooldowns")
    .doc(pairID(requesterUID, targetUID));
  const targetProfileReference = database.collection("socialProfiles").doc(targetUID);

  await database.runTransaction(async transaction => {
    const [targetProfile, existingRequest, relationship, blockedByMe, blockedByOther, cooldown] =
      await Promise.all([
        transaction.get(targetProfileReference),
        transaction.get(requestReference),
        transaction.get(relationshipReference),
        transaction.get(outgoingBlock),
        transaction.get(incomingBlock),
        transaction.get(cooldownReference)
      ]);

    if (!targetProfile.exists || targetProfile.data()?.isSearchable !== true) {
      throw new HttpsError("not-found", "profile-not-found");
    }
    if (blockedByMe.exists || blockedByOther.exists) {
      throw new HttpsError("permission-denied", "blocked");
    }
    if (existingRequest.exists || relationship.exists) {
      throw new HttpsError("already-exists", "relationship-exists");
    }
    const retryAfter = cooldown.data()?.retryAfter as Timestamp | undefined;
    if (retryAfter && retryAfter.toMillis() > Date.now()) {
      throw new HttpsError("failed-precondition", "follow-cooldown");
    }

    transaction.set(requestReference, {
      requesterUID,
      targetUID,
      state: "pending",
      createdAt: FieldValue.serverTimestamp(),
      schemaVersion: 1
    });
  });

  return { created: true };
});

export const searchSocialProfiles = onCall({ region, enforceAppCheck }, async request => {
  const uid = authenticatedUID(request.auth);
  const prefix = requiredString(request.data?.prefix, "prefix", 20).toLowerCase();
  if (!/^[a-z0-9._]{2,20}$/.test(prefix)) {
    throw new HttpsError("invalid-argument", "prefix-invalid");
  }
  await enforceRateLimit(uid, "profile-search", 10 * 60, 60);
  const cursor = typeof request.data?.cursor === "string" ? request.data.cursor : undefined;
  const requestedLimit = typeof request.data?.limit === "number" ? request.data.limit : 20;
  const limit = Math.max(1, Math.min(20, Math.trunc(requestedLimit)));

  const candidateLimit = Math.min(200, limit * 5 + 1);
  let query = database.collection("usernames")
    .orderBy("__name__")
    .endAt(prefix + "\uf8ff")
    .limit(candidateLimit);
  query = cursor ? query.startAfter(cursor) : query.startAt(prefix);
  const snapshot = await query.get();
  const blockReferences = snapshot.docs.flatMap(document => {
    const otherUID = document.data().uid;
    if (typeof otherUID !== "string" || otherUID === uid) return [];
    return [
      database.collection("blocks").doc(pairID(uid, otherUID)),
      database.collection("blocks").doc(pairID(otherUID, uid))
    ];
  });
  const blockSnapshots = blockReferences.length > 0
    ? await database.getAll(...blockReferences)
    : [];
  const blockedPaths = new Set(
    blockSnapshots.filter(document => document.exists).map(document => document.ref.path)
  );

  const visible = [];
  let lastProcessedID: string | null = null;
  let processedCount = 0;
  for (const document of snapshot.docs) {
    processedCount += 1;
    lastProcessedID = document.id;
    const data = document.data();
    const otherUID = data.uid;
    if (typeof otherUID !== "string" || otherUID === uid) continue;
    const blocked = blockedPaths.has(database.collection("blocks").doc(pairID(uid, otherUID)).path) ||
      blockedPaths.has(database.collection("blocks").doc(pairID(otherUID, uid)).path);
    if (!blocked) visible.push(document);
    if (visible.length === limit) break;
  }
  const hasMore = processedCount < snapshot.docs.length || snapshot.docs.length === candidateLimit;

  return {
    profiles: visible.map(document => {
      const data = document.data();
      return {
        uid: data.uid,
        displayName: data.displayName,
        username: data.username,
        avatarEmoji: data.avatarEmoji ?? "",
        avatarColorHex: data.avatarColorHex ?? "#C084FC",
        updatedAtMillis: data.updatedAt instanceof Timestamp
          ? data.updatedAt.toMillis()
          : Date.now()
      };
    }),
    nextCursor: hasMore ? lastProcessedID : null
  };
});

export const reportSocialProfile = onCall({ region, enforceAppCheck }, async request => {
  const reporterUID = authenticatedUID(request.auth);
  const reportedUID = requiredString(request.data?.reportedUID, "reportedUID", 128);
  const reason = requiredString(request.data?.reason, "reason", 240);
  if (reporterUID === reportedUID) {
    throw new HttpsError("invalid-argument", "cannot-report-self");
  }

  await enforceRateLimit(reporterUID, "report", 24 * 60 * 60, 10);
  const reportedProfile = await database.collection("socialProfiles").doc(reportedUID).get();
  if (!reportedProfile.exists) {
    throw new HttpsError("not-found", "profile-not-found");
  }
  await database.collection("reports").add({
    reporterUID,
    reportedUID,
    reason,
    status: "pending",
    createdAt: FieldValue.serverTimestamp(),
    schemaVersion: 1
  });
  return { recorded: true };
});

export const manageSocialBlock = onCall({ region, enforceAppCheck }, async request => {
  const blockerUID = authenticatedUID(request.auth);
  const blockedUID = requiredString(request.data?.blockedUID, "blockedUID", 128);
  const shouldBlock = request.data?.blocked === true;
  if (blockerUID === blockedUID) {
    throw new HttpsError("invalid-argument", "cannot-block-self");
  }
  await enforceRateLimit(blockerUID, "block-change", 60 * 60, 20);

  const blockReference = database.collection("blocks")
    .doc(pairID(blockerUID, blockedUID));
  if (!shouldBlock) {
    await blockReference.delete();
    return { blocked: false };
  }

  const batch = database.batch();
  batch.set(blockReference, {
    blockerUID,
    blockedUID,
    createdAt: FieldValue.serverTimestamp(),
    schemaVersion: 1
  });
  batch.delete(database.collection("follows").doc(pairID(blockerUID, blockedUID)));
  batch.delete(database.collection("follows").doc(pairID(blockedUID, blockerUID)));
  batch.delete(database.collection("followRequests").doc(pairID(blockerUID, blockedUID)));
  batch.delete(database.collection("followRequests").doc(pairID(blockedUID, blockerUID)));
  await batch.commit();
  return { blocked: true };
});

export const maintainFollowCooldown = onDocumentWritten(
  { document: "followRequests/{requestID}", region },
  async event => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || after) return;
    const requesterUID = before.requesterUID;
    const targetUID = before.targetUID;
    if (typeof requesterUID !== "string" || typeof targetUID !== "string") return;

    const relationship = await database.collection("follows")
      .doc(pairID(requesterUID, targetUID)).get();
    if (relationship.exists) return;
    await database.collection("followCooldowns")
      .doc(pairID(requesterUID, targetUID)).set({
        requesterUID,
        targetUID,
        retryAfter: Timestamp.fromMillis(Date.now() + 24 * 60 * 60 * 1000),
        updatedAt: FieldValue.serverTimestamp()
      });
  }
);

export const moderateReport = onCall({ region, enforceAppCheck }, async request => {
  authenticatedUID(request.auth);
  if (request.auth?.token.moderator !== true) {
    throw new HttpsError("permission-denied", "moderator-required");
  }
  const reportID = requiredString(request.data?.reportID, "reportID", 128);
  const status = requiredString(request.data?.status, "status", 24);
  if (!["reviewing", "resolved", "dismissed"].includes(status)) {
    throw new HttpsError("invalid-argument", "status-invalid");
  }
  await database.collection("reports").doc(reportID).update({
    status,
    reviewedAt: FieldValue.serverTimestamp(),
    reviewerUID: request.auth.uid
  });
  return { updated: true };
});

async function recomputeCounts(uid: string): Promise<void> {
  const [followers, following] = await Promise.all([
    database.collection("follows").where("followingUID", "==", uid).count().get(),
    database.collection("follows").where("followerUID", "==", uid).count().get()
  ]);
  await database.collection("socialCounters").doc(uid).set({
    uid,
    followerCount: Math.max(0, followers.data().count),
    followingCount: Math.max(0, following.data().count),
    updatedAt: FieldValue.serverTimestamp(),
    schemaVersion: 1
  });
}

export const maintainSocialCounters = onDocumentWritten(
  { document: "follows/{followID}", region },
  async event => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    const uids = new Set<string>();
    for (const data of [before, after]) {
      if (typeof data?.followerUID === "string") uids.add(data.followerUID);
      if (typeof data?.followingUID === "string") uids.add(data.followingUID);
    }
    await Promise.all([...uids].map(recomputeCounts));
  }
);

async function deleteQuery(collection: string, field: string, uid: string): Promise<void> {
  const snapshots = await database.collection(collection).where(field, "==", uid).get();
  if (snapshots.empty) return;
  const writer = database.bulkWriter();
  snapshots.docs.forEach(document => writer.delete(document.ref));
  await writer.close();
}

async function deleteStoragePrefix(prefix: string): Promise<void> {
  const bucket = getStorage().bucket();
  await bucket.deleteFiles({ prefix, force: true });
}

export const deleteBodyXAccount = onCall(
  { region, timeoutSeconds: 540, memory: "1GiB", enforceAppCheck },
  async request => {
    const uid = authenticatedUID(request.auth);
    const authenticationTime = Number(request.auth?.token.auth_time ?? 0);
    if (authenticationTime <= 0 || Date.now() / 1000 - authenticationTime > 10 * 60) {
      throw new HttpsError("failed-precondition", "recent-authentication-required");
    }
    const requestID = requiredString(request.data?.requestID, "requestID", 64);
    const stateReference = database.collection("accountDeletionStates").doc(uid);
    await stateReference.set({
      uid,
      requestID,
      status: "running",
      updatedAt: FieldValue.serverTimestamp()
    }, { merge: true });

    const profileReference = database.collection("socialProfiles").doc(uid);
    const profile = await profileReference.get();
    const username = profile.data()?.normalizedUsername;

    const deleteJobs: Array<Promise<void>> = [
      deleteQuery("followRequests", "requesterUID", uid),
      deleteQuery("followRequests", "targetUID", uid),
      deleteQuery("follows", "followerUID", uid),
      deleteQuery("follows", "followingUID", uid),
      deleteQuery("blocks", "blockerUID", uid),
      deleteQuery("blocks", "blockedUID", uid),
      deleteQuery("sharedEncounters", "ownerUID", uid),
      deleteQuery("sharedEncounters", "recipientUID", uid)
    ];
    await Promise.all(deleteJobs);

    const reports = await database.collection("reports").where("reporterUID", "==", uid).get();
    const reportWriter = database.bulkWriter();
    reports.docs.forEach(document => reportWriter.update(document.ref, {
      reporterUID: FieldValue.delete(),
      reporterDeleted: true
    }));
    await reportWriter.close();

    await Promise.all([
      database.recursiveDelete(database.collection("privateSync").doc(uid)),
      deleteStoragePrefix(`privateSync/${uid}/`),
      deleteStoragePrefix(`socialAvatars/${uid}/`)
    ]);

    const batch = database.batch();
    batch.delete(database.collection("accountProfiles").doc(uid));
    batch.delete(profileReference);
    batch.delete(database.collection("statisticsPrivacy").doc(uid));
    batch.delete(database.collection("sharedStatistics").doc(uid));
    batch.delete(database.collection("socialCounters").doc(uid));
    if (typeof username === "string" && username.length > 0) {
      batch.delete(database.collection("usernames").doc(username));
    }
    batch.set(stateReference, {
      uid,
      requestID,
      status: "auth-deletion",
      updatedAt: FieldValue.serverTimestamp()
    });
    await batch.commit();

    await getAuth().deleteUser(uid);
    await stateReference.set({
      uid,
      requestID,
      status: "completed",
      completedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()
    });
    return { deleted: true };
  }
);

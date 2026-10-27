import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { deleteApp, initializeApp } from "firebase/app";
import {
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  getAuth
} from "firebase/auth";
import {
  connectFirestoreEmulator,
  doc,
  getDoc,
  getFirestore,
  serverTimestamp,
  setDoc,
  writeBatch
} from "firebase/firestore";
import {
  connectFunctionsEmulator,
  getFunctions,
  httpsCallable
} from "firebase/functions";

const projectId = process.env.GCLOUD_PROJECT ?? "demo-body-x-integration";
const host = "127.0.0.1";
const clients = [];

before(async () => {
  await fetch(
    `http://${host}:8080/emulator/v1/projects/${projectId}/databases/(default)/documents`,
    { method: "DELETE" }
  );
});

after(async () => {
  await Promise.all(clients.map(client => deleteApp(client.app)));
});

async function makeClient(name) {
  const app = initializeApp({ apiKey: "demo-key", projectId }, name);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${host}:9099`, { disableWarnings: true });
  const database = getFirestore(app);
  connectFirestoreEmulator(database, host, 8080);
  const functions = getFunctions(app, "europe-west1");
  connectFunctionsEmulator(functions, host, 5001);

  const credential = await createUserWithEmailAndPassword(
    auth,
    `${name}@bodyx.test`,
    "BodyX-Test-2026!"
  );
  const client = { app, auth, database, functions, uid: credential.user.uid };
  clients.push(client);
  return client;
}

async function createSocialProfile(client, username) {
  const batch = writeBatch(client.database);
  batch.set(doc(client.database, `socialProfiles/${client.uid}`), {
    uid: client.uid,
    displayName: username,
    username,
    normalizedUsername: username,
    avatarEmoji: "",
    avatarColorHex: "#C084FC",
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    schemaVersion: 1,
    isPrivate: true,
    isSearchable: true
  });
  batch.set(doc(client.database, `usernames/${username}`), {
    uid: client.uid,
    username,
    displayName: username,
    avatarEmoji: "",
    avatarColorHex: "#C084FC",
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  await batch.commit();
}

test("callable follow flow, shared statistics, and revocation work together", async () => {
  const alice = await makeClient("alice-integration");
  const bob = await makeClient("bob-integration");
  await createSocialProfile(alice, "alice.integration");
  await createSocialProfile(bob, "bob.integration");

  const sendRequest = httpsCallable(alice.functions, "sendFollowRequest");
  const result = await sendRequest({ targetUID: bob.uid });
  assert.equal(result.data.created, true);

  const relationshipID = `${alice.uid}_${bob.uid}`;
  const requestReference = doc(bob.database, `followRequests/${relationshipID}`);
  assert.equal((await getDoc(requestReference)).data().state, "pending");

  const acceptance = writeBatch(bob.database);
  acceptance.set(doc(bob.database, `follows/${relationshipID}`), {
    followerUID: alice.uid,
    followingUID: bob.uid,
    createdAt: serverTimestamp(),
    schemaVersion: 1
  });
  acceptance.delete(requestReference);
  await acceptance.commit();

  const publish = writeBatch(bob.database);
  publish.set(doc(bob.database, `statisticsPrivacy/${bob.uid}`), {
    ownerUID: bob.uid,
    bodyCount: true,
    preliCount: false,
    kissCount: false,
    uniquePeopleCount: false,
    currentYearCount: false,
    averageRating: false,
    monthlyTrend: false,
    activityHeatmap: false,
    contextBreakdown: false,
    topCity: false,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  publish.set(doc(bob.database, `sharedStatistics/${bob.uid}`), {
    ownerUID: bob.uid,
    bodyCount: 12,
    updatedAt: serverTimestamp(),
    schemaVersion: 1
  });
  await publish.commit();

  const shared = await getDoc(doc(alice.database, `sharedStatistics/${bob.uid}`));
  assert.equal(shared.data().bodyCount, 12);

  const block = httpsCallable(bob.functions, "manageSocialBlock");
  const blockResult = await block({ blockedUID: alice.uid, blocked: true });
  assert.equal(blockResult.data.blocked, true);
  await assert.rejects(
    getDoc(doc(bob.database, `follows/${relationshipID}`)),
    error => error?.code === "permission-denied"
  );

  await assert.rejects(
    getDoc(doc(alice.database, `sharedStatistics/${bob.uid}`)),
    error => error?.code === "permission-denied"
  );
});

test("callables reject unauthenticated access", async () => {
  const app = initializeApp({ apiKey: "demo-key", projectId }, "anonymous-integration");
  clients.push({ app });
  const functions = getFunctions(app, "europe-west1");
  connectFunctionsEmulator(functions, host, 5001);

  await assert.rejects(
    httpsCallable(functions, "sendFollowRequest")({ targetUID: "someone" }),
    error => error?.code === "functions/unauthenticated"
  );
});

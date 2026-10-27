import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { readFile } from "node:fs/promises";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment
} from "@firebase/rules-unit-testing";
import {
  Bytes,
  Timestamp,
  doc,
  getDoc,
  setDoc
} from "firebase/firestore";
import {
  deleteObject,
  getBytes,
  ref,
  uploadBytes
} from "firebase/storage";

const projectId = "demo-body-x-rules";
let environment;

before(async () => {
  environment = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: await readFile(new URL("../firestore.rules", import.meta.url), "utf8")
    },
    storage: {
      rules: await readFile(new URL("../storage.rules", import.meta.url), "utf8")
    }
  });
});

after(async () => {
  await environment.cleanup();
});

function encryptedRecord(ownerUID, revision = 1) {
  const ciphertext = Bytes.fromUint8Array(new Uint8Array(64).fill(7));
  return {
    ownerUID,
    schemaVersion: 1,
    kind: "encounter",
    revision,
    modifiedAt: Timestamp.now(),
    isDeleted: false,
    ciphertext,
    ciphertextSize: 64
  };
}

test("owner can create and read an encrypted record", async () => {
  const owner = environment.authenticatedContext("owner").firestore();
  const reference = doc(owner, "privateSync/owner/records/" + "a".repeat(64));
  await assertSucceeds(setDoc(reference, encryptedRecord("owner")));
  await assertSucceeds(getDoc(reference));
});

test("another authenticated uid cannot read or write the journal", async () => {
  const owner = environment.authenticatedContext("owner").firestore();
  const attacker = environment.authenticatedContext("attacker").firestore();
  const path = "privateSync/owner/records/" + "b".repeat(64);
  await assertSucceeds(setDoc(doc(owner, path), encryptedRecord("owner")));
  await assertFails(getDoc(doc(attacker, path)));
  await assertFails(setDoc(doc(attacker, path), encryptedRecord("attacker")));
});

test("plaintext-shaped or oversized records are rejected", async () => {
  const owner = environment.authenticatedContext("owner").firestore();
  const plaintextPath = "privateSync/owner/records/" + "c".repeat(64);
  await assertFails(setDoc(doc(owner, plaintextPath), {
    ...encryptedRecord("owner"),
    ciphertext: "private note",
    ciphertextSize: 12
  }));

  const oversizedPath = "privateSync/owner/records/" + "d".repeat(64);
  await assertFails(setDoc(doc(owner, oversizedPath), {
    ...encryptedRecord("owner"),
    ciphertextSize: 850001
  }));
});

test("revision must advance exactly once", async () => {
  const owner = environment.authenticatedContext("owner").firestore();
  const reference = doc(owner, "privateSync/owner/records/" + "e".repeat(64));
  await assertSucceeds(setDoc(reference, encryptedRecord("owner", 1)));
  await assertFails(setDoc(reference, encryptedRecord("owner", 3)));
  await assertSucceeds(setDoc(reference, encryptedRecord("owner", 2)));
  const snapshot = await assertSucceeds(getDoc(reference));
  assert.equal(snapshot.data().revision, 2);
});

test("owner can upload, read, and delete an encrypted attachment", async () => {
  const storage = environment.authenticatedContext("owner").storage();
  const reference = ref(storage, "privateSync/owner/attachments/" + "a".repeat(64));
  const encryptedPayload = new Uint8Array(64).fill(9);

  await assertSucceeds(uploadBytes(reference, encryptedPayload, {
    contentType: "application/octet-stream"
  }));
  const downloaded = await assertSucceeds(getBytes(reference));
  assert.deepEqual(new Uint8Array(downloaded), encryptedPayload);
  await assertSucceeds(deleteObject(reference));
});

test("storage rejects another account, plaintext metadata, and invalid paths", async () => {
  const owner = environment.authenticatedContext("owner").storage();
  const attacker = environment.authenticatedContext("attacker").storage();
  const validPath = "privateSync/owner/attachments/" + "b".repeat(64);

  await assertSucceeds(uploadBytes(ref(owner, validPath), new Uint8Array(64).fill(3), {
    contentType: "application/octet-stream"
  }));
  await assertFails(getBytes(ref(attacker, validPath)));
  await assertFails(uploadBytes(ref(attacker, validPath), new Uint8Array(64).fill(4), {
    contentType: "application/octet-stream"
  }));
  await assertFails(uploadBytes(
    ref(owner, "privateSync/owner/attachments/not-a-digest"),
    new TextEncoder().encode("private note"),
    { contentType: "text/plain" }
  ));
});

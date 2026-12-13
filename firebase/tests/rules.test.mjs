// Security rules tests for firebase/firestore.rules and firebase/storage.rules (Phase 4 word packs).
// Needs the emulators; from the repo root:
//   cd firebase/tests && npm install && cd ../..
//   firebase emulators:exec --only firestore,storage --project demo-wordfinder "cd firebase/tests && $(command -v node) --test rules.test.mjs"
// emulators:exec sets FIRESTORE_EMULATOR_HOST and FIREBASE_STORAGE_EMULATOR_HOST; the ports also match firebase.json.
import { readFileSync } from "node:fs";
import { after, before, beforeEach, describe, test } from "node:test";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";

const PROJECT_ID = "demo-wordfinder";
const MANIFEST = "content/manifest";
const PACK = "content/en/v3.json";
const rules = (name) => readFileSync(new URL(`../${name}`, import.meta.url), "utf8");

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: rules("firestore.rules"), host: "127.0.0.1", port: 8080 },
    storage: { rules: rules("storage.rules"), host: "127.0.0.1", port: 9199 },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.clearStorage();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(MANIFEST).set({ format: 1, version: 3, minAppBuild: 20000, packs: [] });
    await db.doc("players/someone").set({ nickname: "seed" });
    const storage = ctx.storage();
    await storage.ref(PACK).putString('{"format":1}', "raw", { contentType: "application/json; charset=utf-8" });
    await storage.ref("other/file.json").putString("{}", "raw", { contentType: "application/json" });
  });
});

const clients = {
  unauthenticated: () => env.unauthenticatedContext(),
  anonymous: () => env.authenticatedContext("anon-uid", { firebase: { sign_in_provider: "anonymous" } }),
};

for (const [name, makeContext] of Object.entries(clients)) {
  describe(`${name} client`, () => {
    test("can read the content manifest", async () => {
      await assertSucceeds(makeContext().firestore().doc(MANIFEST).get());
    });

    test("can read a pack", async () => {
      await assertSucceeds(makeContext().storage().ref(PACK).getMetadata());
    });

    test("cannot create, update or delete content in Firestore", async () => {
      const db = makeContext().firestore();
      await assertFails(db.doc(MANIFEST).set({ version: 999 }));
      await assertFails(db.doc(MANIFEST).update({ version: 999 }));
      await assertFails(db.doc(MANIFEST).delete());
      await assertFails(db.doc("content/other").set({ x: 1 }));
    });

    test("cannot upload, overwrite or delete packs in Storage", async () => {
      const storage = makeContext().storage();
      await assertFails(storage.ref(PACK).putString("{}", "raw", { contentType: "application/json" }));
      await assertFails(storage.ref("content/en/v4.json").putString("{}", "raw", { contentType: "application/json" }));
      await assertFails(storage.ref(PACK).updateMetadata({ cacheControl: "no-cache" }));
      await assertFails(storage.ref(PACK).delete());
    });

    test("cannot read or write anything else", async () => {
      const ctx = makeContext();
      await assertFails(ctx.firestore().doc("players/someone").get());
      await assertFails(ctx.firestore().doc("players/anon-uid").set({ nickname: "me" }));
      await assertFails(ctx.firestore().collection("leaderboards").get());
      await assertFails(ctx.storage().ref("other/file.json").getMetadata());
      await assertFails(ctx.storage().ref("other/new.json").putString("{}", "raw", { contentType: "application/json" }));
    });
  });
}

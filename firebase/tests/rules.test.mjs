// Security rules tests for firebase/firestore.rules and firebase/storage.rules
// (Phase 4 word packs, Phase 6 players and leaderboards).
// Needs the emulators; from the repo root:
//   cd firebase/tests && npm install && cd ../..
//   firebase emulators:exec --only firestore,storage --project demo-wordfinder "cd firebase/tests && $(command -v node) --test rules.test.mjs"
// emulators:exec sets FIRESTORE_EMULATOR_HOST and FIREBASE_STORAGE_EMULATOR_HOST; the ports also match firebase.json.
import { readFileSync } from "node:fs";
import { after, before, beforeEach, describe, test } from "node:test";
import { serverTimestamp } from "firebase/firestore";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";

const PROJECT_ID = "demo-wordfinder";
const MANIFEST = "content/manifest";
const PACK = "content/en/v3.json";
const BOARD = "timed5-en-all";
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
    await db.doc("players/someone").set({ nickname: "Someone" });
    await db.doc("players/anon-uid").set({ nickname: "QuietOtter42", createdAt: new Date() });
    await db.doc("playerMeta/anon-uid").set({ boards: [BOARD], lastSubmitAt: 1 });
    await db.doc(`leaderboards/${BOARD}`).set({ realCount: 1, seedCount: 1, seedsHidden: false });
    await db.doc(`leaderboards/${BOARD}/entries/anon-uid`).set({ nickname: "QuietOtter42", score: 9, timeMs: 300000, isSeed: false });
    await db.doc(`leaderboards/${BOARD}/entries/seed_000`).set({ nickname: "Олена7", score: 8, timeMs: 300000, isSeed: true });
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
      await assertFails(ctx.firestore().doc("players/someone").set({ nickname: "Taken" }));
      await assertFails(ctx.firestore().doc("players/someone").delete());
      await assertFails(ctx.firestore().doc("playerMeta/anon-uid").get());
      await assertFails(ctx.firestore().doc("playerMeta/anon-uid").set({ lastSubmitAt: 0 }));
      await assertFails(ctx.firestore().doc("daily/1").get());
      await assertFails(ctx.storage().ref("other/file.json").getMetadata());
      await assertFails(ctx.storage().ref("other/new.json").putString("{}", "raw", { contentType: "application/json" }));
    });

    test("can never create, update or delete leaderboard entries or board docs", async () => {
      const db = makeContext().firestore();
      const entry = { nickname: "Cheater", score: 99, timeMs: 1, updatedAt: new Date(), isSeed: false };
      await assertFails(db.doc(`leaderboards/${BOARD}/entries/anon-uid`).set(entry));
      await assertFails(db.doc(`leaderboards/${BOARD}/entries/anon-uid`).update({ score: 50 }));
      await assertFails(db.doc(`leaderboards/${BOARD}/entries/anon-uid`).delete());
      await assertFails(db.doc(`leaderboards/${BOARD}/entries/new-uid`).set(entry));
      await assertFails(db.doc(`leaderboards/${BOARD}/entries/seed_000`).delete());
      await assertFails(db.doc(`leaderboards/${BOARD}`).set({ seedsHidden: true }));
      await assertFails(db.doc(`leaderboards/${BOARD}`).delete());
      await assertFails(db.doc("leaderboards/timed2-uk-all").set({ realCount: 0 }));
    });
  });
}

describe("unauthenticated client and leaderboards", () => {
  test("cannot read boards or entries, or write a player", async () => {
    const db = clients.unauthenticated().firestore();
    await assertFails(db.collection(`leaderboards/${BOARD}/entries`).get());
    await assertFails(db.doc(`leaderboards/${BOARD}`).get());
    await assertFails(db.doc("players/anon-uid").get());
    await assertFails(db.doc("players/anon-uid").update({ nickname: "Hacker" }));
  });
});

describe("signed-in player", () => {
  const me = () => clients.anonymous().firestore();
  const fresh = () => env.authenticatedContext("new-uid", { firebase: { sign_in_provider: "anonymous" } }).firestore();

  test("can read boards and entries, sorted and counted like the app does", async () => {
    await assertSucceeds(me().doc(`leaderboards/${BOARD}`).get());
    await assertSucceeds(me().collection(`leaderboards/${BOARD}/entries`).orderBy("score", "desc").limit(50).get());
    await assertSucceeds(me().doc(`leaderboards/${BOARD}/entries/seed_000`).get());
  });

  test("can read, rename and delete only its own player doc", async () => {
    await assertSucceeds(me().doc("players/anon-uid").get());
    await assertSucceeds(me().doc("players/anon-uid").update({ nickname: "Тарас_42" }));
    await assertSucceeds(me().doc("players/anon-uid").update({ nickname: "Мар’яна" }));
    await assertSucceeds(me().doc("players/anon-uid").delete());
  });

  test("creates its player doc with a nickname and the server time only", async () => {
    await assertSucceeds(fresh().doc("players/new-uid").set({ nickname: "Swift Fox", createdAt: serverTimestamp() }));
  });

  test("cannot create a player doc with other fields, a client time or a bad nickname", async () => {
    const ref = fresh().doc("players/new-uid");
    await assertFails(ref.set({ nickname: "Swift Fox" }));
    await assertFails(ref.set({ nickname: "Swift Fox", createdAt: new Date(0) }));
    await assertFails(ref.set({ nickname: "Swift Fox", createdAt: serverTimestamp(), isPro: true }));
    await assertFails(ref.set({ nickname: "Swift Fox", createdAt: serverTimestamp(), score: 99 }));
    for (const bad of ["ab", "A".repeat(17), "<script>", "Owl🦉", 42]) {
      await assertFails(ref.set({ nickname: bad, createdAt: serverTimestamp() }));
    }
  });

  test("can change only the nickname, never createdAt or extra fields", async () => {
    const ref = me().doc("players/anon-uid");
    await assertFails(ref.update({ createdAt: serverTimestamp() }));
    await assertFails(ref.update({ nickname: "Swift Fox", countryCode: "UA" }));
    await assertFails(ref.update({ nickname: "no" }));
    await assertFails(ref.set({ nickname: "Swift Fox", createdAt: serverTimestamp() }));
  });
});

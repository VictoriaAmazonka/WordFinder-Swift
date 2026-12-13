// End-to-end: the deployed callables refuse requests without auth or App Check.
// Needs the functions, auth and Firestore emulators (see leaderboard.test.ts for the command, with
// --only functions,auth,firestore). Skipped when the functions emulator is not running.
import assert from "node:assert/strict";
import { test } from "node:test";

const PROJECT = "demo-wordfinder";
const functionsHost = process.env.FUNCTIONS_EMULATOR_HOST ?? "127.0.0.1:5001";
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const skip = !authHost && "functions and auth emulators not running";

async function call(name: string, data: unknown, headers: Record<string, string> = {}) {
  const response = await fetch(`http://${functionsHost}/${PROJECT}/europe-west1/${name}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: JSON.stringify({ data }),
  });
  return { status: response.status, body: (await response.json()) as { result?: unknown; error?: { status: string } } };
}

async function anonymousIdToken(): Promise<string> {
  const response = await fetch(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ returnSecureToken: true }),
  });
  return ((await response.json()) as { idToken: string }).idToken;
}

const game = { mode: "timed5", lang: "en", score: 7, timeMs: 300_000 };

test("submitScore and deletePlayerData refuse a request without sign-in", { skip }, async () => {
  for (const name of ["submitScore", "deletePlayerData"]) {
    const { status, body } = await call(name, game);
    assert.equal(status, 401, name);
    assert.equal(body.error?.status, "UNAUTHENTICATED", name);
  }
});

const daily = { mode: "daily", number: 13, lang: "uk", score: 5, timeMs: 140_000 };

test("submitScore refuses a signed-in request without an App Check token", { skip }, async () => {
  const token = await anonymousIdToken();
  for (const data of [game, daily]) {
    const { status, body } = await call("submitScore", data, { Authorization: `Bearer ${token}` });
    assert.equal(status, 401, data.mode);
    assert.equal(body.error?.status, "UNAUTHENTICATED", data.mode);
  }
});

test("a daily result without sign-in is refused too", { skip }, async () => {
  const { status, body } = await call("submitScore", daily);
  assert.equal(status, 401);
  assert.equal(body.error?.status, "UNAUTHENTICATED");
});

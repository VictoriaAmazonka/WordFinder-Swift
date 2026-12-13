// WordFinder Cloud Functions (Phase 6, daily boards Phase 7; needs the Blaze plan).
// Deploy: Docs/Firebase.md → "Global rating" and "Daily Challenge".
//   submitScore       callable  auth + App Check; validates, keeps the best, rate-limits; returns rank and size per board.
//                               `mode: "daily"` (Phase 7): one result per player on daily-{n}-{lang}, the first one stays
//   deletePlayerData  callable  auth + App Check; removes players/{uid}, playerMeta/{uid} and all entries, daily boards
//                               included (Apple 5.1.1(v))
//   onPlayerWritten   Firestore trigger on players/{uid}: copies the filtered nickname into the player's entries
//   refreshSeeds      scheduled daily 00:10 UTC: tops up seeded results (functions/seed-config.json), including
//                     today's and tomorrow's daily boards
// The daily/{n} word docs are written by `wordgen daily` (Admin SDK), not by a function.
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { logger, setGlobalOptions } from "firebase-functions/v2";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import * as leaderboard from "./leaderboard";
import { Handles, loadJSON, ProfanityFilter } from "./nickname";
import { loadSeedConfig } from "./seeds";

/** Same region as the app's `LeaderboardConfig.functionsRegion`. */
export const REGION = "europe-west1";
setGlobalOptions({ region: REGION, maxInstances: 10 });

initializeApp();

let context: leaderboard.Context | undefined;
function ctx(): leaderboard.Context {
  context ??= {
    db: getFirestore(),
    filter: ProfanityFilter.load(),
    handles: loadJSON<Handles>("handles.json"),
    config: loadSeedConfig(),
  };
  return context;
}

/** Callables require a signed-in (anonymous is fine) player and a valid App Check token. */
const callable = { enforceAppCheck: true, cors: false };

function requireUid(auth: { uid: string } | undefined): string {
  if (!auth?.uid) throw new HttpsError("unauthenticated", "Sign in first.");
  return auth.uid;
}

export const submitScore = onCall(callable, async (request) => {
  const uid = requireUid(request.auth);
  const result = await leaderboard.submitScore(ctx(), uid, request.data);
  if (!result.ok) {
    logger.info("submitScore refused", { reason: result.rejection.reason });
    throw new HttpsError(result.rejection.code, result.rejection.reason);
  }
  return { standings: result.standings };
});

export const deletePlayerData = onCall(callable, async (request) => {
  const uid = requireUid(request.auth);
  return leaderboard.deletePlayerData(ctx(), uid);
});

export const onPlayerWritten = onDocumentWritten("players/{uid}", async (event) => {
  const after = event.data?.after;
  if (!after?.exists) return;
  await leaderboard.propagateNickname(ctx(), event.params.uid, after.data()?.nickname);
});

export const refreshSeeds = onSchedule({ schedule: "every day 00:10", timeZone: "UTC" }, async () => {
  const added = await leaderboard.refreshSeeds(ctx());
  logger.info("refreshSeeds", added);
});

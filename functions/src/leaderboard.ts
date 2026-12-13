// Firestore side of the global rating (Phase 6) and the Daily Challenge boards (Phase 7). The HTTPS wrappers are in index.ts; this file takes a
// Firestore instance so the emulator tests (test/emulator) can call it directly.
//
// Collections (clients can only read leaderboards and write their own players/{uid} nickname; firestore.rules):
//   players/{uid}                          {nickname, createdAt}                       written by the app
//   playerMeta/{uid}                       {boards[], lastSubmitAt, windowStart, windowCount}  server only
//   leaderboards/{boardId}                 {mode, lang, period, realCount, seedCount, seedsHidden, lastSeedAt}
//   leaderboards/daily-{n}-{lang}          {kind: "daily", number, lang, realCount, seedCount, seedsHidden, lastSeedAt}
//   leaderboards/{boardId}/entries/{uid}   {nickname, score, timeMs, updatedAt, isSeed}
// Mode boards keep each player's best (score, then time). A daily board keeps a player's FIRST accepted result
// and orders by score desc, then timeMs asc.
import { FieldValue, Firestore, Timestamp, Transaction } from "firebase-admin/firestore";
import {
  boardsForGame, dailyBoardId, dailyNumber, Lang, LIVE_MODES, Mode, parseBoardId, weekPeriod, weekStart, boardId as makeBoardId,
} from "./boards";
import { Handles, hash32, ProfanityFilter, publicNickname } from "./nickname";
import { makeRng, planDailySeeds, planSeeds, SeedConfig, SeedEntry, seedsVisible, weeklyTarget } from "./seeds";
import {
  checkDailyPlausible, checkJump, checkPlausible, checkRate, isBetter, isDailyPayload, parseDailySubmission, parseSubmission,
  RateState, Rejection, StoredEntry,
} from "./validation";

export interface Context {
  db: Firestore;
  filter: ProfanityFilter;
  handles: Handles;
  config: SeedConfig;
}

export interface BoardStanding {
  boardId: string;
  period: "all" | "week" | "daily";
  /** The player's best on this board (may be an older, better result); on a daily board the first result. */
  score: number;
  /** Daily boards only: the stored result's time (ties on score are ordered by it). */
  timeMs?: number;
  /** This game improved the stored best. */
  improved: boolean;
  /** 1-based; ties share a rank. Counts seeds while the board still shows them. */
  rank: number;
  /** Entries on the board as shown (seeds included while visible). */
  total: number;
}

export type SubmitResult = { ok: true; standings: BoardStanding[] } | { ok: false; rejection: Rejection };

const entryRef = (db: Firestore, board: string, uid: string) =>
  db.collection("leaderboards").doc(board).collection("entries").doc(uid);

function asEntry(data: FirebaseFirestore.DocumentData | undefined): StoredEntry | undefined {
  if (!data || typeof data.score !== "number") return undefined;
  return { score: data.score, timeMs: typeof data.timeMs === "number" ? data.timeMs : Number.MAX_SAFE_INTEGER };
}

/**
 * Rank and size of a board as players see it (seeds hidden once enough real players arrived).
 * Mode boards: 1 + count(score > s), ties share a rank. Daily boards (pass `timeMs`):
 * 1 + count(score > s) + count(score == s && timeMs < t).
 */
export async function standing(db: Firestore, board: string, score: number, seedsHidden: boolean, timeMs?: number) {
  let entries: FirebaseFirestore.Query = db.collection("leaderboards").doc(board).collection("entries");
  if (seedsHidden) entries = entries.where("isSeed", "==", false);
  const [above, faster, total] = await Promise.all([
    entries.where("score", ">", score).count().get(),
    timeMs === undefined ? Promise.resolve(undefined)
      : entries.where("score", "==", score).where("timeMs", "<", timeMs).count().get(),
    entries.count().get(),
  ]);
  return { rank: above.data().count + (faster?.data().count ?? 0) + 1, total: total.data().count };
}

export async function submitScore(ctx: Context, uid: string, data: unknown, now = new Date()): Promise<SubmitResult> {
  if (isDailyPayload(data)) return submitDaily(ctx, uid, data, now);
  const parsed = parseSubmission(data);
  if ("code" in parsed) return { ok: false, rejection: parsed };
  const plausible = checkPlausible(parsed);
  if (plausible) return { ok: false, rejection: plausible };

  const { db } = ctx;
  const boards = boardsForGame(parsed.mode, parsed.lang, now);
  const metaRef = db.collection("playerMeta").doc(uid);

  const outcome = await db.runTransaction(async (tx: Transaction) => {
    const [metaSnap, playerSnap, ...rest] = await tx.getAll(
      metaRef,
      db.collection("players").doc(uid),
      ...boards.map((b) => entryRef(db, b, uid)),
      ...boards.map((b) => db.collection("leaderboards").doc(b)),
    );
    const entrySnaps = rest.slice(0, boards.length);
    const boardSnaps = rest.slice(boards.length);
    const meta = (metaSnap.data() ?? {}) as RateState & { boards?: string[] };

    const rate = checkRate(parsed, meta, now.getTime());
    if (rate.rejection) {
      tx.set(metaRef, rate.next, { merge: true });
      return { rejection: rate.rejection };
    }
    const jump = checkJump(parsed.score, asEntry(entrySnaps[0].data())?.score);
    if (jump) {
      tx.set(metaRef, rate.next, { merge: true });
      return { rejection: jump };
    }

    const nickname = publicNickname(uid, playerSnap.data()?.nickname, ctx.filter, ctx.handles);
    const candidate = { score: parsed.score, timeMs: parsed.timeMs };
    const results = boards.map((board, i) => {
      const existing = asEntry(entrySnaps[i].data());
      const improved = isBetter(candidate, existing);
      const boardData = boardSnaps[i].data() ?? {};
      const realCount = (typeof boardData.realCount === "number" ? boardData.realCount : 0) + (existing ? 0 : 1);
      const seedsHidden = boardData.seedsHidden === true || !seedsVisible(realCount, ctx.config);
      if (improved) {
        tx.set(entryRef(db, board, uid), {
          nickname, score: candidate.score, timeMs: candidate.timeMs,
          updatedAt: Timestamp.fromDate(now), isSeed: false,
        });
      }
      const parsedBoard = parseBoardId(board);
      tx.set(db.collection("leaderboards").doc(board), {
        mode: parsed.mode, lang: parsed.lang, period: parsedBoard?.kind === "mode" ? parsedBoard.period : "all",
        realCount, seedsHidden, updatedAt: Timestamp.fromDate(now),
      }, { merge: true });
      return { board, improved, best: improved ? candidate.score : existing!.score, seedsHidden };
    });
    tx.set(metaRef, { ...rate.next, boards: FieldValue.arrayUnion(...boards) }, { merge: true });
    return { results };
  });

  if ("rejection" in outcome && outcome.rejection) return { ok: false, rejection: outcome.rejection };
  const standings = await Promise.all(outcome.results!.map(async (r) => {
    const { rank, total } = await standing(db, r.board, r.best, r.seedsHidden);
    return {
      boardId: r.board, period: r.board.endsWith("-all") ? "all" as const : "week" as const,
      score: r.best, improved: r.improved, rank, total,
    };
  }));
  return { ok: true, standings };
}

/**
 * Daily Challenge result (Phase 7) for the board daily-{n}-{lang}: each word language has its own five words, so
 * players are ranked only against the same words. When daily/{n} is published, it must hold words for `lang`
 * (otherwise "wrong-language"); an unpublished day (the app's bundled fallback) is accepted. The first accepted
 * result on a board stays: a later submit (a retry, a replay) gets the stored standing back with improved = false,
 * and is not rate-limited. No jump check (5 words at most).
 */
async function submitDaily(ctx: Context, uid: string, data: unknown, now: Date): Promise<SubmitResult> {
  const parsed = parseDailySubmission(data);
  if ("code" in parsed) return { ok: false, rejection: parsed };
  const plausible = checkDailyPlausible(parsed, now);
  if (plausible) return { ok: false, rejection: plausible };

  const { db } = ctx;
  const board = dailyBoardId(parsed.number, parsed.lang);
  const metaRef = db.collection("playerMeta").doc(uid);
  const boardRef = db.collection("leaderboards").doc(board);

  const outcome = await db.runTransaction(async (tx: Transaction) => {
    const [metaSnap, playerSnap, entrySnap, boardSnap, daySnap] = await tx.getAll(
      metaRef, db.collection("players").doc(uid), entryRef(db, board, uid), boardRef,
      db.collection("daily").doc(String(parsed.number)));
    if (daySnap.exists && !dayHasLanguage(daySnap.data(), parsed.lang)) {
      return { rejection: { code: "failed-precondition", reason: "wrong-language" } as Rejection };
    }
    const boardData = boardSnap.data() ?? {};
    const storedReal = typeof boardData.realCount === "number" ? boardData.realCount : 0;
    const existing = asEntry(entrySnap.data());
    if (existing) {
      const seedsHidden = boardData.seedsHidden === true || !seedsVisible(storedReal, ctx.config);
      return { result: { best: existing, improved: false, seedsHidden } };
    }
    const meta = (metaSnap.data() ?? {}) as RateState;
    const rate = checkRate(parsed, meta, now.getTime());
    if (rate.rejection) {
      tx.set(metaRef, rate.next, { merge: true });
      return { rejection: rate.rejection };
    }
    const nickname = publicNickname(uid, playerSnap.data()?.nickname, ctx.filter, ctx.handles);
    const candidate = { score: parsed.score, timeMs: parsed.timeMs };
    const realCount = storedReal + 1;
    const seedsHidden = boardData.seedsHidden === true || !seedsVisible(realCount, ctx.config);
    tx.set(entryRef(db, board, uid), { nickname, ...candidate, updatedAt: Timestamp.fromDate(now), isSeed: false });
    tx.set(boardRef, { kind: "daily", number: parsed.number, lang: parsed.lang, realCount, seedsHidden, updatedAt: Timestamp.fromDate(now) },
      { merge: true });
    tx.set(metaRef, { ...rate.next, boards: FieldValue.arrayUnion(board) }, { merge: true });
    return { result: { best: candidate, improved: true, seedsHidden } };
  });

  if (outcome.rejection) return { ok: false, rejection: outcome.rejection };
  const { best, improved, seedsHidden } = outcome.result!;
  const { rank, total } = await standing(db, board, best.score, seedsHidden, best.timeMs);
  return {
    ok: true,
    standings: [{ boardId: board, period: "daily", score: best.score, timeMs: best.timeMs, improved, rank, total }],
  };
}

/** Does a published daily/{n} doc have the five word ids of `lang`? */
export function dayHasLanguage(doc: Record<string, unknown> | undefined, lang: Lang): boolean {
  const words = (doc?.words ?? {}) as Record<string, unknown>;
  const list = words[lang];
  return Array.isArray(list) && list.length > 0;
}

/** Apple 5.1.1(v): removes players/{uid}, playerMeta/{uid} and every entry of the player. */
export async function deletePlayerData(ctx: Context, uid: string): Promise<{ deletedEntries: number }> {
  const { db } = ctx;
  const metaRef = db.collection("playerMeta").doc(uid);
  const meta = (await metaRef.get()).data();
  const boards: string[] = Array.isArray(meta?.boards) ? meta!.boards : [];
  let deletedEntries = 0;
  for (const board of boards) {
    await db.runTransaction(async (tx) => {
      const ref = entryRef(db, board, uid);
      const boardRef = db.collection("leaderboards").doc(board);
      const [entry, boardSnap] = await tx.getAll(ref, boardRef);
      if (!entry.exists || entry.data()?.isSeed === true) return;
      tx.delete(ref);
      const realCount = Math.max(0, (boardSnap.data()?.realCount ?? 1) - 1);
      tx.set(boardRef, { realCount, seedsHidden: !seedsVisible(realCount, ctx.config) }, { merge: true });
      deletedEntries += 1;
    });
  }
  await db.collection("players").doc(uid).delete();
  await metaRef.delete();
  return { deletedEntries };
}

/** players/{uid} changed: copy the (filtered) nickname to the player's entries. */
export async function propagateNickname(ctx: Context, uid: string, stored: unknown): Promise<number> {
  const { db } = ctx;
  const meta = (await db.collection("playerMeta").doc(uid).get()).data();
  const boards: string[] = Array.isArray(meta?.boards) ? meta!.boards : [];
  const nickname = publicNickname(uid, stored, ctx.filter, ctx.handles);
  let updated = 0;
  for (const board of boards) {
    const ref = entryRef(db, board, uid);
    const snap = await ref.get();
    if (!snap.exists || snap.data()?.nickname === nickname) continue;
    await ref.update({ nickname });
    updated += 1;
  }
  return updated;
}

type SeedJob =
  | { kind: "mode"; board: string; mode: Mode; lang: Lang; target: number; from: Date; period: string }
  | { kind: "daily"; board: string; number: number; lang: Lang; target: number };

/**
 * Scheduled (daily): tops up seeds on the live boards. All-time boards get `allTimeCount` seeds once;
 * the current week's board grows towards `weeklyCount` over the week; today's and tomorrow's daily boards
 * (UTC day numbers, one per language) get `dailyCount` once each. Boards with enough real players get none (and hide the ones they have).
 */
export async function refreshSeeds(ctx: Context, now = new Date()): Promise<Record<string, number>> {
  const { db, config } = ctx;
  const added: Record<string, number> = {};
  const jobs: SeedJob[] = [];
  for (const lang of config.languages) {
    for (const mode of LIVE_MODES) {
      if (!config.modes[mode]) continue;
      jobs.push({
        kind: "mode", board: makeBoardId(mode, lang, "all"), mode, lang, period: "all", target: config.allTimeCount,
        from: new Date(now.getTime() - config.allTimeSpreadDays * 86_400_000),
      });
      jobs.push({
        kind: "mode", board: makeBoardId(mode, lang, weekPeriod(now)), mode, lang, period: "week",
        target: weeklyTarget(config, now), from: weekStart(now),
      });
    }
  }
  for (const number of [dailyNumber(now), dailyNumber(now) + 1]) {
    if (number < 1) continue;
    for (const lang of config.languages) {
      jobs.push({ kind: "daily", board: dailyBoardId(number, lang), number, lang, target: config.dailyCount });
    }
  }
  for (const job of jobs) {
    const boardRef = db.collection("leaderboards").doc(job.board);
    const data = (await boardRef.get()).data() ?? {};
    const realCount = typeof data.realCount === "number" ? data.realCount : 0;
    if (data.seedsHidden === true || !seedsVisible(realCount, config)) {
      added[job.board] = 0;
      continue;
    }
    const seedCount = typeof data.seedCount === "number" ? data.seedCount : 0;
    const missing = job.target - seedCount;
    if (missing <= 0) {
      added[job.board] = 0;
      continue;
    }
    const rng = makeRng(hash32(`${job.board}|${now.toISOString().slice(0, 10)}`));
    let seeds: SeedEntry[];
    if (job.kind === "daily") {
      seeds = planDailySeeds({ number: job.number, lang: job.lang, count: missing, startIndex: seedCount, rng },
        config, ctx.handles);
    } else {
      const lastSeedAt: Date | undefined = data.lastSeedAt instanceof Timestamp ? data.lastSeedAt.toDate() : undefined;
      const from = job.period === "week" && lastSeedAt && lastSeedAt > job.from ? lastSeedAt : job.from;
      seeds = planSeeds({ mode: job.mode, lang: job.lang, count: missing, startIndex: seedCount, from, to: now, rng },
        config, ctx.handles);
    }
    const batch = db.batch();
    for (const seed of seeds) {
      batch.set(boardRef.collection("entries").doc(seed.id), {
        nickname: seed.nickname, score: seed.score, timeMs: seed.timeMs,
        updatedAt: Timestamp.fromDate(seed.updatedAt), isSeed: true,
      });
    }
    const kind = job.kind === "daily" ? { kind: "daily", number: job.number, lang: job.lang }
      : { mode: job.mode, lang: job.lang, period: job.period };
    batch.set(boardRef, {
      ...kind, seedCount: seedCount + seeds.length, realCount, seedsHidden: false, lastSeedAt: Timestamp.fromDate(now),
    }, { merge: true });
    await batch.commit();
    added[job.board] = seeds.length;
  }
  return added;
}

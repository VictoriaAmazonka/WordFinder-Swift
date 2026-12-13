// Nicknames (Phase 6): format, profanity filter (EN + UK lists in data/profanity.json) and generated handles.
// The app runs the same checks before saving (WordFinder/Services/Leaderboard/NicknamePolicy.swift, same
// list in WordFinder/Resources/Profanity.json); the server is the authority because only entries are public.
import { readFileSync } from "node:fs";
import { join } from "node:path";

const DATA_DIR = join(__dirname, "..", "..", "data");

interface ProfanityList {
  contains: { en: string[]; uk: string[] };
  exact: { en: string[]; uk: string[] };
}

export interface Handles {
  adjectives: string[];
  nouns: string[];
  namesEn: string[];
  namesUk: string[];
}

export function loadJSON<T>(name: string): T {
  return JSON.parse(readFileSync(join(DATA_DIR, name), "utf8")) as T;
}

export const NICKNAME_MIN = 3;
export const NICKNAME_MAX = 16;

/** Letters (Latin, Cyrillic), digits, space, `_ - . '` and the typographic apostrophe used in Ukrainian. */
const ALLOWED = /^[A-Za-z0-9Ѐ-ӿ _.'’-]+$/;
const LETTER = /[A-Za-zЀ-ӿ]/g;

const LEET: Record<string, string> = { "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s", "!": "i" };
/** Cyrillic letters that look Latin → Latin (to check EN roots typed in Cyrillic). */
const TO_LATIN: Record<string, string> = {
  а: "a", в: "b", е: "e", є: "e", к: "k", м: "m", н: "h", о: "o", р: "p", с: "c", т: "t", у: "y", х: "x",
  і: "i", ї: "i",
};
/** Latin letters that look Cyrillic → Cyrillic, and Ukrainian/Russian vowel variants folded together. */
const TO_CYRILLIC: Record<string, string> = {
  a: "а", b: "в", c: "с", e: "е", h: "н", i: "и", k: "к", m: "м", o: "о", p: "р", t: "т", x: "х", y: "у",
  і: "и", ї: "и", й: "и", ы: "и", є: "е", э: "е", ё: "е", ґ: "г", ъ: "ь",
};

/** Trims, collapses inner spaces and NFC-normalizes what the player typed. */
export function cleanNickname(raw: string): string {
  return raw.normalize("NFC").trim().replace(/\s+/g, " ");
}

export type FormatProblem = "tooShort" | "tooLong" | "characters" | "letters";

export function formatProblem(nickname: string): FormatProblem | null {
  const length = [...nickname].length;
  if (length < NICKNAME_MIN) return "tooShort";
  if (length > NICKNAME_MAX) return "tooLong";
  if (!ALLOWED.test(nickname) || nickname !== cleanNickname(nickname)) return "characters";
  if ((nickname.match(LETTER) ?? []).length < 2) return "letters";
  return null;
}

function fold(text: string, table: Record<string, string>): string {
  let out = "";
  for (const char of text.toLowerCase()) {
    const leet = LEET[char] ?? char;
    out += table[leet] ?? leet;
  }
  return out;
}

function collapse(text: string): string {
  return text.replace(/(.)\1+/gu, "$1");
}

function lettersOnly(text: string): string {
  return text.replace(/[^a-zЀ-ӿ]/gu, "");
}

/** Words of a name: split at non-letters, digits and camelCase humps ("QuietAss42" → quiet, ass). */
function tokens(nickname: string): string[] {
  return nickname
    .replace(/([a-zа-џ])([A-ZЀ-Я])/gu, "$1 $2")
    .split(/[^A-Za-zЀ-ӿ]+/u)
    .filter(Boolean);
}

export class ProfanityFilter {
  private readonly containsLatin: string[];
  private readonly containsCyrillic: string[];
  private readonly exactLatin: Set<string>;
  private readonly exactCyrillic: Set<string>;

  constructor(list: ProfanityList) {
    const latin = (w: string) => collapse(lettersOnly(fold(w, TO_LATIN)));
    const cyrillic = (w: string) => collapse(lettersOnly(fold(w, TO_CYRILLIC)));
    this.containsLatin = list.contains.en.map(latin);
    this.containsCyrillic = list.contains.uk.map(cyrillic);
    this.exactLatin = new Set(list.exact.en.map(latin));
    this.exactCyrillic = new Set(list.exact.uk.map(cyrillic));
  }

  static load(): ProfanityFilter {
    return new ProfanityFilter(loadJSON<ProfanityList>("profanity.json"));
  }

  isProfane(nickname: string): boolean {
    const latin = collapse(lettersOnly(fold(nickname, TO_LATIN)));
    const cyrillic = collapse(lettersOnly(fold(nickname, TO_CYRILLIC)));
    if (this.containsLatin.some((root) => root && latin.includes(root))) return true;
    if (this.containsCyrillic.some((root) => root && cyrillic.includes(root))) return true;
    for (const token of tokens(nickname)) {
      if (this.exactLatin.has(collapse(lettersOnly(fold(token, TO_LATIN))))) return true;
      if (this.exactCyrillic.has(collapse(lettersOnly(fold(token, TO_CYRILLIC))))) return true;
    }
    return false;
  }
}

/** FNV-1a, so a uid always maps to the same default handle. */
export function hash32(text: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
}

/** "QuietOtter42": what a player is called until they pick a nickname (or when theirs is refused). */
export function defaultNickname(uid: string, handles: Handles): string {
  const h = hash32(uid);
  const adjective = handles.adjectives[h % handles.adjectives.length];
  const noun = handles.nouns[Math.floor(h / 31) % handles.nouns.length];
  const number = 10 + (Math.floor(h / 997) % 90);
  return `${adjective}${noun}${number}`;
}

/** The nickname shown on boards: the player's own if it is valid and clean, else their default handle. */
export function publicNickname(uid: string, stored: unknown, filter: ProfanityFilter, handles: Handles): string {
  if (typeof stored === "string") {
    const nickname = cleanNickname(stored);
    if (formatProblem(nickname) === null && !filter.isProfane(nickname)) return nickname;
  }
  return defaultNickname(uid, handles);
}

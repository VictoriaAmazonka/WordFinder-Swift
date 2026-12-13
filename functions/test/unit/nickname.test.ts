import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { cleanNickname, defaultNickname, formatProblem, Handles, loadJSON, ProfanityFilter, publicNickname } from "../../src/nickname";

const filter = ProfanityFilter.load();
const handles = loadJSON<Handles>("handles.json");

test("format: 3–16 characters, letters, digits, space and _ - . '", () => {
  assert.equal(formatProblem("Owl"), null);
  assert.equal(formatProblem("Тарас_42"), null);
  assert.equal(formatProblem("Мар’яна"), null);
  assert.equal(formatProblem("Ґанок-Їжак"), null);
  assert.equal(formatProblem("ab"), "tooShort");
  assert.equal(formatProblem("A".repeat(17)), "tooLong");
  assert.equal(formatProblem("Owl🦉"), "characters");
  assert.equal(formatProblem("<b>Owl</b>"), "characters");
  assert.equal(formatProblem(" Owl"), "characters");
  assert.equal(formatProblem("12345"), "letters");
  assert.equal(cleanNickname("  Quiet   Owl "), "Quiet Owl");
});

test("profanity: roots anywhere, look-alike letters, digits for letters, repeated letters", () => {
  for (const bad of ["fuck", "FuckYou", "f.u.c.k", "fuuuuck", "fu_ck99", "sh1tty", "BigAss", "ass", "Dick42",
    "хуй", "Хуйло", "xуй", "пизда", "пiзда", "бля", "Сука7", "ебанат", "Їбанько", "мудак", "курва", "жид", "nаzi"]) {
    assert.ok(filter.isProfane(bad), bad);
  }
});

test("profanity: innocent words that contain short bad words stay allowed", () => {
  for (const good of ["Classic", "Assistant", "Grasshopper", "Dickens", "Peacock", "Cocktail", "Titan", "Sextant",
    "Scrabble", "Analyst", "Japan", "Тарас", "Страх", "Небо", "Сукня", "Олена", "Лайнер", "QuietOtter42"]) {
    assert.ok(!filter.isProfane(good), good);
  }
});

test("default nicknames are stable, valid, clean and short", () => {
  const seen = new Set<string>();
  for (let i = 0; i < 500; i++) {
    const name = defaultNickname(`uid-${i}`, handles);
    assert.equal(formatProblem(name), null, name);
    assert.ok(!filter.isProfane(name), name);
    seen.add(name);
  }
  assert.equal(defaultNickname("abc", handles), defaultNickname("abc", handles));
  assert.ok(seen.size > 450, "unique-ish");
});

test("the public nickname falls back to the default for bad or missing names", () => {
  assert.equal(publicNickname("u1", "Quiet Owl", filter, handles), "Quiet Owl");
  assert.equal(publicNickname("u1", "  Quiet   Owl ", filter, handles), "Quiet Owl");
  assert.equal(publicNickname("u1", "fuckface", filter, handles), defaultNickname("u1", handles));
  assert.equal(publicNickname("u1", undefined, filter, handles), defaultNickname("u1", handles));
  assert.equal(publicNickname("u1", "x", filter, handles), defaultNickname("u1", handles));
});

test("the app bundles the same word lists", () => {
  const root = join(__dirname, "..", "..", "..");
  for (const [server, app] of [["profanity.json", "Profanity.json"], ["handles.json", "Handles.json"]]) {
    const bundled = readFileSync(join(root, "..", "WordFinder", "Resources", app), "utf8");
    const source = readFileSync(join(root, "data", server), "utf8");
    assert.equal(bundled, source, `copy functions/data/${server} to WordFinder/Resources/${app}`);
  }
});

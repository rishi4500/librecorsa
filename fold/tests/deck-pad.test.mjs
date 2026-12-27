// node --test fold/tests/
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Resources/deck-pad.js", import.meta.url), "utf8");

function page(realPads = []) {
  const events = [];
  const posts = [];
  const shown = new Set();
  let tick = null;
  const root = { append() {}, toggleAttribute: (n, on) => (on ? shown.add(n) : shown.delete(n)) };
  const window = {
    dispatchEvent: (e) => events.push(e),
    webkit: { messageHandlers: { foldDeck: { postMessage: (b) => posts.push(b) } } },
  };
  const navigator = { getGamepads: () => realPads };
  const document = { documentElement: root, createElement: () => ({}), querySelector: (s) => (shown.has(s) ? {} : null) };
  vm.runInNewContext(source, { window, navigator, document, performance, Event, setInterval: (f) => (tick = f) });
  return { window, navigator, events, posts, shown, tick: () => tick() };
}

test("no pad until the deck is up, none after it folds away", () => {
  const p = page();
  assert.equal(p.navigator.getGamepads().length, 0);
  p.window.__foldDeck.setActive(true);
  assert.equal(p.navigator.getGamepads()[0].mapping, "standard");
  assert.ok(p.shown.has("data-fold-deck"));
  p.window.__foldDeck.setActive(false);
  assert.equal(p.navigator.getGamepads().length, 0);
  assert.deepEqual(p.events.map((e) => e.type), ["gamepadconnected", "gamepaddisconnected"]);
});

test("analogue values arrive, clamped, and are let go when the deck folds away", () => {
  const p = page();
  p.window.__foldDeck.setActive(true);
  p.window.__foldDeck.set(-3, [0, 0, 0, 0, 0, 0, 0.25, 0.8]);
  const pad = p.navigator.getGamepads()[0];
  assert.equal(pad.axes[0], -1);
  assert.equal(pad.buttons[6].value, 0.25);
  assert.equal(pad.buttons[7].value, 0.8);
  assert.equal(pad.buttons.length, 17);
  p.window.__foldDeck.set(NaN, [NaN]);
  assert.equal(p.navigator.getGamepads()[0].axes[0], 0);
  p.window.__foldDeck.set(1, [1]);
  p.window.__foldDeck.setActive(false);
  p.window.__foldDeck.setActive(true);
  assert.equal(p.navigator.getGamepads()[0].buttons[0].value, 0);
});

test("the deck or a real controller, never both", () => {
  const xbox = { id: "Xbox", connected: true };
  const p = page([xbox]);
  assert.deepEqual([...p.navigator.getGamepads()], [xbox]);
  p.window.__foldDeck.setActive(true);
  assert.equal(p.navigator.getGamepads().length, 1);
  assert.match(p.navigator.getGamepads()[0].id, /Fold Deck/);
  p.window.__foldDeck.setActive(false);
  assert.deepEqual([...p.navigator.getGamepads()], [xbox]);
});

test("driving is told once per change, and a pause is not driving", () => {
  const p = page();
  p.tick(); p.tick();
  p.shown.add("[data-touch-controls]"); p.tick(); p.tick();
  p.shown.add('[data-nav-zone="rail"], [aria-modal="true"]'); p.tick();
  assert.deepEqual(p.posts.filter((b) => "driving" in b).map((b) => b.driving), [false, true, false]);
});

// Runs in the page before the game does. The native controls below the fold (DeckView.swift) reach the game as one more
// standard-mapping controller in navigator.getGamepads(), so every pad binding and setting of the game applies to them.
// The page also tells the app whether a car is being driven, so the deck can switch between driving and menu controls.
(() => {
  if (window.__foldDeck) return;
  const ID = "Fold Deck (STANDARD GAMEPAD)";
  const BUTTONS = 17;
  const MENU = '[data-nav-zone="rail"], [aria-modal="true"]';
  const real = navigator.getGamepads ? navigator.getGamepads.bind(navigator) : () => [];
  let active = false;
  let axes = [0, 0, 0, 0];
  let values = new Array(BUTTONS).fill(0);
  let stamp = performance.now();

  const snapshot = () => ({
    id: ID,
    index: 0,
    connected: active,
    mapping: "standard",
    timestamp: stamp,
    axes: axes.slice(),
    buttons: values.map((v) => ({ value: v, pressed: v > 0.5, touched: v > 0 })),
    vibrationActuator: null,
  });

  Object.defineProperty(navigator, "getGamepads", {
    configurable: true,
    value: () => {
      // One or the other: two pads would fight over the car. The app keeps the deck off while a real controller is in use
      return active ? [snapshot()] : Array.from(real() || []);
    },
  });

  const announce = (type) => {
    const event = new Event(type);
    Object.defineProperty(event, "gamepad", { value: snapshot() });
    window.dispatchEvent(event);
  };

  const clamp = (v, lo, hi) => (Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : 0);

  // The deck takes the place of the game's own touch controls while it is up
  const style = document.createElement("style");
  style.textContent = "html[data-fold-deck] [data-touch-controls]{display:none!important}";
  const addStyle = () => (document.head || document.documentElement)?.append(style);
  if (document.documentElement) addStyle();
  else document.addEventListener("DOMContentLoaded", addStyle, { once: true });

  window.__foldDeck = {
    /** The deck drives (true), or is folded away or left for a real controller (false) */
    setActive(on) {
      document.documentElement.toggleAttribute("data-fold-deck", on);
      if (on === active) return;
      axes = [0, 0, 0, 0];
      values = new Array(BUTTONS).fill(0);
      stamp = performance.now();
      active = on;
      announce(on ? "gamepadconnected" : "gamepaddisconnected");
    },
    /** steer -1..1 (right is +), then every button 0..1 in standard-mapping order */
    set(steer, buttons) {
      axes = [clamp(steer, -1, 1), 0, 0, 0];
      values = Array.from({ length: BUTTONS }, (_, i) => clamp(buttons[i] ?? 0, 0, 1));
      stamp = performance.now();
    },
  };

  const post = (body) => window.webkit?.messageHandlers?.foldDeck?.postMessage(body);
  let told = null;
  const watch = () => {
    // The game mounts its touch controls for a drive only. Its pause menu has a rail; settings, results and the like are
    // modal dialogs
    const driving = !!document.querySelector("[data-touch-controls]") && !document.querySelector(MENU);
    if (driving === told) return;
    told = driving;
    post({ driving });
  };
  setInterval(watch, 250);
  post({ ready: true });
})();

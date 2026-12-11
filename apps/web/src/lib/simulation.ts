// A five-hour Claude session, replayed in about a minute and a half. One store
// drives every simulated surface on the page: the menu bar, the popover, the
// terminal, the phone, the widgets and the notifications.
// Wording and pace rules follow the app (Pace.swift, PaceViews.swift,
// NotificationService.swift); every number is made up.

export type Pace = "ok" | "early" | "stop";

export interface PaceResult {
  p: Pace;
  words: string;
  /** Fraction of the window that has elapsed, 0–1. */
  frac: number;
  /** Simulated time the limit runs out, when it runs out early. */
  runOut?: number;
}

const WINDOW = 5 * 3600; // Claude session window, seconds
const SPEED = 225; // simulated seconds per real second: 5 h in 80 s
const RATE = 100 / 12000; // percent per simulated second: unattended, the limit lands at 3 h 20 m
const START = 9 * 3600 + 41 * 60;
const MIN_FRACTION = 0.25; // UsageWindow.minimumElapsedFractionForEstimate
const EMIT_EVERY = 0.08; // seconds between UI updates while running

/** Pace, as UsageWindow.pace(at:) decides it. */
export function paceOf(used: number, now: number, resetAt: number): PaceResult {
  const start = resetAt - WINDOW;
  const elapsed = now - start;
  const frac = Math.min(1, Math.max(0, elapsed / WINDOW));
  if (used >= 100) return { p: "stop", words: "Limit reached", frac };
  if (frac >= MIN_FRACTION && used > 0) {
    const runOut = start + (elapsed * 100) / used;
    if (runOut < resetAt)
      return { p: "early", words: "Runs out early", frac, runOut };
  }
  return {
    p: "ok",
    words: frac < MIN_FRACTION ? "Too early to estimate" : "Lasts to reset",
    frac,
  };
}

/** "2:41 pm", or "2:41" without the period. */
export function clock(sec: number, ampm = true) {
  const s = ((Math.floor(sec) % 86400) + 86400) % 86400;
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const t = `${h % 12 || 12}:${String(m).padStart(2, "0")}`;
  return ampm ? `${t} ${h < 12 ? "am" : "pm"}` : t;
}

/** "4h 20m", as resetDescription words it. */
export function dur(sec: number) {
  const m = Math.max(0, Math.ceil(sec / 60));
  return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`;
}

/** "4 hr, 20 min", the abbreviated components style. */
export function countdown(sec: number) {
  const m = Math.max(0, Math.floor(sec / 60));
  const h = Math.floor(m / 60);
  const r = m % 60;
  return h ? `${h} hr, ${r} min` : `${r} min`;
}

/** "2:38:10", a live countdown timer. */
export function timer(sec: number) {
  const s = Math.max(0, Math.floor(sec));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const ss = String(s % 60).padStart(2, "0");
  return h ? `${h}:${String(m).padStart(2, "0")}:${ss}` : `${m}:${ss}`;
}

/** The last snapshot the "Mac" shared with the "phone". */
export interface SharedSnapshot {
  pct: number;
  weekly: number;
  pace: PaceResult;
}

export interface LogLine {
  id: number;
  kind: "" | "u" | "ok" | "err";
  text: string;
}

export interface Toast {
  id: number;
  title: string;
  body: string;
  leaving: boolean;
}

export interface SimState {
  now: number;
  resetAt: number;
  used: number;
  weekly: number;
  cost: number;
  limited: boolean;
  paused: boolean;
  popoverOpen: boolean;
  shared: SharedSnapshot;
  syncAt: number;
  /** Changes on every share, to replay the sync dot's ping. */
  syncCount: number;
  log: LogLine[];
  toasts: Toast[];
  announcement: string;
}

const PROMPTS = [
  "fix the flaky checkout test",
  "now make it faster",
  "actually, undo that",
  "why is CI red?",
  "add retries to the webhook",
  "rename it back",
  "write the migration",
  "ok ship it",
  "one more refactor",
];
const WORK = [
  "Reading src/billing/invoice.ts",
  "Edited 3 files",
  "Running 142 tests",
  'Searching for "retryPolicy"',
  "Reading the stack trace",
  "Edited checkout.test.ts",
  "Thinking",
  "Running the type checker",
  "Reading package.json",
];

function share(used: number, weekly: number, now: number, resetAt: number) {
  return {
    pct: Math.min(100, Math.floor(used)),
    weekly: Math.floor(weekly),
    pace: paceOf(used, now, resetAt),
  };
}

const initialNow = START + 40 * 60;
const initialReset = START + WINDOW;

const S: SimState = {
  now: initialNow,
  resetAt: initialReset,
  used: 22,
  weekly: 31,
  cost: 12.4,
  limited: false,
  paused: false,
  popoverOpen: true,
  shared: share(22, 31, initialNow, initialReset),
  syncAt: initialNow,
  syncCount: 0,
  log: [
    { id: 0, kind: "u", text: "> fix the flaky checkout test" },
    { id: 1, kind: "", text: "⏺ Reading src/billing/invoice.ts" },
    { id: 2, kind: "", text: "⏺ Edited 3 files" },
  ],
  toasts: [],
  announcement: "",
};

const initialSnapshot: SimState = { ...S };
let snapshot = initialSnapshot;
const listeners = new Set<() => void>();
const fired = new Set<number>();
let nextId = 3;
let promptIndex = 1;
let workIndex = 2;
let limitedSpeed = SPEED;
let lastPace: Pace = "ok";
let sincePublish = 0;
let sinceLog = 0;
let sinceEmit = 0;

function emit() {
  sinceEmit = 0;
  snapshot = { ...S };
  for (const listener of listeners) listener();
}

export function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

export const getSnapshot = () => snapshot;
export const getServerSnapshot = () => initialSnapshot;

function line(kind: LogLine["kind"], text: string) {
  S.log = [...S.log, { id: nextId++, kind, text }].slice(-6);
}

function publish() {
  S.shared = share(S.used, S.weekly, S.now, S.resetAt);
  S.syncAt = S.now;
  S.syncCount++;
  sincePublish = 0;
}

function toast(title: string, body: string) {
  const id = nextId++;
  S.toasts = [...S.toasts, { id, title, body, leaving: false }].slice(-2);
  setTimeout(() => {
    S.toasts = S.toasts.map((t) => (t.id === id ? { ...t, leaving: true } : t));
    emit();
    setTimeout(() => {
      S.toasts = S.toasts.filter((t) => t.id !== id);
      emit();
    }, 350);
  }, 4500);
}

function checkEvents() {
  for (const threshold of [25, 50, 75]) {
    if (S.used >= threshold && !fired.has(threshold)) {
      fired.add(threshold);
      toast(
        `Claude Current session: ${threshold}%`,
        `You've used ${threshold}% of your current session limit. Resets in ${dur(S.resetAt - S.now)}.`,
      );
    }
  }
  if (S.used >= 100 && !S.limited) return hitLimit();
  const p = paceOf(S.used, S.now, S.resetAt).p;
  if (p !== lastPace) {
    lastPace = p;
    if (p === "early")
      S.announcement =
        "Simulated: Claude now runs out before the session resets.";
  }
}

function hitLimit() {
  S.used = 100;
  S.limited = true;
  lastPace = "stop";
  limitedSpeed = Math.max(SPEED, (S.resetAt - S.now) / 10); // never wait more than about 10 s
  const message = `You've reached your current session limit. Resets in ${dur(S.resetAt - S.now)}.`;
  toast("Claude Current session: 100%", message);
  line("err", `✗ Session limit reached. Resets ${clock(S.resetAt)}`);
  S.announcement = `Simulated limit reached. ${message}`;
  publish();
}

function reset() {
  S.now = S.resetAt;
  S.resetAt += WINDOW;
  S.used = 0;
  S.limited = false;
  lastPace = "ok";
  fired.clear();
  toast(
    "Claude Current session reset",
    "Your current session limit has reset.",
  );
  line("ok", "✓ Limit reset. Back to work.");
  S.announcement = "Simulated limit reset.";
  publish();
}

function burn(sim: number, weight: number) {
  S.now += sim;
  S.used += sim * RATE * weight;
  S.weekly += sim * 0.0004;
  S.cost += sim * 0.0009;
}

export function sendPrompt() {
  if (S.limited) {
    if (S.paused) {
      reset();
      emit();
    }
    return;
  }
  line("u", `> ${PROMPTS[promptIndex++ % PROMPTS.length]}`);
  line("", `⏺ ${WORK[workIndex++ % WORK.length]}`);
  S.used += 3 + (promptIndex % 3);
  S.cost += 0.42;
  if (S.paused) {
    burn(12 * 60, 0.3);
    publish();
  }
  if (S.now >= S.resetAt) reset();
  else checkEvents();
  emit();
}

export function togglePause() {
  S.paused = !S.paused;
  prev = performance.now();
  emit();
}

export function jumpToLimit() {
  if (S.limited) return;
  hitLimit();
  emit();
}

export function setPopoverOpen(open: boolean) {
  S.popoverOpen = open;
  emit();
}

let prev = 0;
let frameId = 0;

function frame(ts: number) {
  const dt = Math.min(0.1, (ts - prev) / 1000);
  prev = ts;
  if (!S.paused) {
    if (S.limited) {
      S.now += dt * limitedSpeed;
      if (S.now >= S.resetAt) reset();
    } else {
      burn(dt * SPEED, 0.75 + 0.5 * Math.sin(ts / 2300));
      sinceLog += dt;
      if (sinceLog > 1.8) {
        sinceLog = 0;
        line("", `⏺ ${WORK[workIndex++ % WORK.length]}`);
      }
      if (S.now >= S.resetAt) reset();
      else checkEvents();
    }
    sincePublish += dt;
    if (sincePublish > 2.5) publish();
    sinceEmit += dt;
    if (sinceEmit >= EMIT_EVERY) emit();
  }
  frameId = requestAnimationFrame(frame);
}

/** Starts the replay. Paused from the start when the visitor prefers reduced motion. */
export function start() {
  if (frameId) return () => {};
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
    S.paused = true;
    emit();
  }
  prev = performance.now();
  frameId = requestAnimationFrame(frame);
  return () => {
    cancelAnimationFrame(frameId);
    frameId = 0;
  };
}

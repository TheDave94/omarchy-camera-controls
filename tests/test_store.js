#!/usr/bin/env node
// Tests for Store.js -- the shared state and command queue behind Panel.qml.
// Loads Store.js after stripping its QML .pragma line, then exercises the real functions.

const assert = require("assert");
const fs = require("fs");
const path = require("path");

const source = fs.readFileSync(path.join(__dirname, "..", "Store.js"), "utf8")
  .replace(/^\s*\.pragma\s+library\s*$/m, "");

const store = new Function(
  source +
    "\nreturn { state, defaultRanges, FIELD_MAP, fieldFor, propForKey, cmdKey, " +
    "isLeader, register, unregister, broadcast, setOptimistic, hasPendingWrite, " +
    "enqueue, applySnapshot, finishExec, finishError, drainNext, getPending: function () { return pendingCmds } };"
)();

function makePanel(name) {
  const calls = [];
  return {
    name,
    calls,
    synced: null,
    syncFromStore(st) {
      this.synced = {
        connected: st.connected,
        brightness: st.brightness,
        hdr: st.hdr,
        whiteBalanceMode: st.whiteBalanceMode,
        framePage: st.framePage,
        ranges: st.ranges,
      };
    },
    execCli(args) {
      calls.push(args);
    },
  };
}

const p1 = makePanel("p1");
const p2 = makePanel("p2");

// 1. Registration: first panel is leader; both receive initial state.
store.register(p1);
store.register(p2);
assert.strictEqual(store.isLeader(p1), true);
assert.strictEqual(store.isLeader(p2), false);
assert.strictEqual(p1.synced.brightness, 50);
assert.strictEqual(p2.synced.brightness, 50);

// 2. Optimistic updates broadcast to every listener.
store.setOptimistic("brightness", 70);
assert.strictEqual(store.state.brightness, 70);
assert.strictEqual(p1.synced.brightness, 70);
assert.strictEqual(p2.synced.brightness, 70);
store.setOptimistic("hdr", true);
assert.strictEqual(store.state.hdr, true);
assert.strictEqual(p2.synced.hdr, true);

// 3. First command runs immediately; duplicate queued key collapses.
store.enqueue(["set", "brightness", "70"], p1);
assert.deepStrictEqual(p1.calls[0], ["set", "brightness", "70"]);
store.enqueue(["set", "brightness", "80"], p1);
store.enqueue(["set", "brightness", "90"], p1);
assert.strictEqual(store.getPending().length, 1);
assert.deepStrictEqual(store.getPending()[0], ["set", "brightness", "90"]);
assert.strictEqual(store.hasPendingWrite("brightness"), true);

// 4. A snapshot does not overwrite a key with a newer write waiting.
store.finishExec(JSON.stringify({
  ok: true,
  connected: true,
  device: "/dev/video0",
  state: {
    brightness: 70,
    sharpness: 61,
    hdr: false,
    white_balance_mode: "manual",
    fov_mode: 1,
  },
  ranges: {
    brightness: { min: 0, max: 100, step: 1, default: 50 },
    sharpness: { min: 0, max: 100, step: 1, default: 50 },
    white_balance: { min: 2300, max: 6500, step: 1, default: 4500 },
    focus: { min: 300, max: 650, step: 1, default: 300 },
    zoom: { min: 100, max: 400, step: 1, default: 100 },
    tilt: { min: -36000, max: 36000, step: 3600, default: 0 },
    pan: { min: -36000, max: 36000, step: 3600, default: 0 },
  },
  stored_only: ["hdr", "fov", "pickup_mode"],
  notes: [],
}));
assert.strictEqual(store.state.brightness, 70);
assert.strictEqual(store.state.sharpness, 61);
assert.strictEqual(store.state.hdr, false);
assert.strictEqual(store.state.whiteBalanceMode, "manual");
assert.strictEqual(store.state.framePage, 1);
assert.deepStrictEqual(p1.calls[1], ["set", "brightness", "90"]);

// A newer write to a different key is protected while the prior command runs.
store.setOptimistic("hdr", true);
store.enqueue(["set", "hdr", "on"], p1);
store.finishExec(JSON.stringify({
  ok: true,
  connected: true,
  state: { brightness: 90, hdr: false },
  ranges: {},
  stored_only: [],
  notes: ["focus: simulated failure"],
}));
assert.strictEqual(store.state.brightness, 90);
assert.strictEqual(store.state.hdr, true, "pending hdr write must survive snapshot");
assert.deepStrictEqual(p1.calls[2], ["set", "hdr", "on"]);
assert.deepStrictEqual(store.state.notes, ["focus: simulated failure"]);

// 5. Once no write is pending, the next snapshot applies normally.
store.finishExec(JSON.stringify({
  ok: true,
  connected: true,
  state: { hdr: true },
  ranges: {},
  stored_only: [],
  notes: [],
}));
assert.strictEqual(store.state.hdr, true);

// 6. Reset commands collapse on the single reset slot and queue a full state.
store.enqueue(["set", "contrast", "75"], p1);
store.finishExec(JSON.stringify({ ok: true, connected: true, state: { contrast: 75 }, ranges: {}, stored_only: [], notes: [] }));
store.enqueue(["reset", "image"], p1);
store.enqueue(["reset", "frame"], p1);
assert.strictEqual(store.getPending().length, 1);
assert.deepStrictEqual(store.getPending()[0], ["reset", "frame"]);
store.finishExec(JSON.stringify({ ok: true, connected: true, state: { contrast: 50 }, ranges: {}, stored_only: [], notes: [] }));
assert.strictEqual(store.state.contrast, 50);

// 7. Helper errors surface and the queue still drains.
store.enqueue(["set", "zoom", "999"], p1);
store.finishError("zoom must be between 1x and 4x");
assert.match(store.state.deviceError, /zoom must be/);
store.finishExec(JSON.stringify({ ok: true, connected: false, error: "", message: "No Anker PowerConf C200 detected", state: {}, ranges: {}, stored_only: [], notes: [] }));
assert.strictEqual(store.state.connected, false);
assert.strictEqual(store.state.deviceMessage, "No Anker PowerConf C200 detected");
assert.strictEqual(store.state.deviceError, "");

// 8. Removing the leader promotes the next panel and drains queued work.
store.enqueue(["set", "saturation", "60"], p1);
store.enqueue(["status"], p1);
store.unregister(p1);
assert.strictEqual(store.isLeader(p2), true);
assert.deepStrictEqual(p2.calls[p2.calls.length - 1], ["status"]);
store.finishExec(JSON.stringify({ ok: true, connected: true, state: { saturation: 60 }, ranges: {}, stored_only: [], notes: [] }));
store.unregister(p2);
assert.strictEqual(store.isLeader(p2), false);

console.log("Store.js tests OK");

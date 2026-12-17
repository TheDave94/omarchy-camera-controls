.pragma library

// Shared state and command queue across every mounted io.github.thedave94.camera-controls bar
// widget (one per monitor), so all panels show the same camera state and rapid
// writes never duplicate v4l2-ctl traffic.

var listeners = []
var leader = null
var pendingCmds = []
var running = false

var defaultRanges = {
  brightness: { min: 0, max: 100, step: 1, default: 50 },
  sharpness: { min: 0, max: 100, step: 1, default: 50 },
  saturation: { min: 0, max: 100, step: 1, default: 50 },
  contrast: { min: 0, max: 100, step: 1, default: 50 },
  white_balance: { min: 2300, max: 6500, step: 1, default: 4500 },
  focus: { min: 300, max: 650, step: 1, default: 300 },
  zoom: { min: 100, max: 400, step: 1, default: 100 },
  tilt: { min: -36000, max: 36000, step: 3600, default: 0 },
  pan: { min: -36000, max: 36000, step: 3600, default: 0 }
}

var state = {
  connected: false,
  deviceError: "",
  devicePath: "",
  deviceMessage: "",
  source: "",
  ranges: defaultRanges,
  storedOnly: [],
  notes: [],
  resolution: "1080P",
  fov: 95,
  framePage: 0,
  antiFlicker: 0,
  antiFlickerHz: 60,
  hdr: false,
  whiteBalanceMode: "auto",
  whiteBalanceK: 4500,
  focusMode: "auto",
  focusValue: 300,
  pickupMode: 0,
  brightness: 50,
  sharpness: 50,
  saturation: 50,
  contrast: 50,
  horizontalFlip: false,
  zoom: 100,
  tilt: 0,
  pan: 0
}

// [CLI / JSON state key, QML property name, type]
var FIELD_MAP = [
  ["resolution", "resolution", "str"],
  ["fov", "fov", "int"],
  ["fov_mode", "framePage", "int"],
  ["anti_flicker", "antiFlicker", "int"],
  ["anti_flicker_hz", "antiFlickerHz", "int"],
  ["hdr", "hdr", "bool"],
  ["white_balance_mode", "whiteBalanceMode", "str"],
  ["white_balance_k", "whiteBalanceK", "int"],
  ["focus_mode", "focusMode", "str"],
  ["focus", "focusValue", "int"],
  ["pickup_mode", "pickupMode", "int"],
  ["brightness", "brightness", "int"],
  ["sharpness", "sharpness", "int"],
  ["saturation", "saturation", "int"],
  ["contrast", "contrast", "int"],
  ["horizontal_flip", "horizontalFlip", "bool"],
  ["zoom", "zoom", "int"],
  ["tilt", "tilt", "int"],
  ["pan", "pan", "int"]
]

function fieldFor(key) {
  for (var i = 0; i < FIELD_MAP.length; i++) {
    if (FIELD_MAP[i][0] === key) return FIELD_MAP[i]
  }
  return null
}

function propForKey(key) {
  var field = fieldFor(key)
  return field ? field[1] : key
}

function cmdKey(args) {
  if (!args || args.length === 0) return ""
  if (args[0] === "set" && args.length > 1) {
    // Treat focus_mode/focus and white_balance_mode/white_balance_k as separate
    // commands like the helper does; only exact duplicate keys collapse.
    return args[1]
  }
  if (args[0] === "reset") return "reset"
  return args[0]
}

function isLeader(panel) {
  return leader === panel
}

function register(panel) {
  if (listeners.indexOf(panel) < 0) listeners.push(panel)
  if (!leader) leader = panel
  panel.syncFromStore(state)
}

function unregister(panel) {
  listeners = listeners.filter(function (p) { return p !== panel })
  if (leader === panel) {
    var wasRunning = running
    running = false
    leader = listeners.length > 0 ? listeners[0] : null
    if (leader && (wasRunning || pendingCmds.length > 0)) {
      drainNext()
    }
  }
}

function broadcast() {
  for (var i = 0; i < listeners.length; i++) {
    listeners[i].syncFromStore(state)
  }
}

function setOptimistic(key, value) {
  var field = fieldFor(key)
  if (!field) return
  var prop = field[1]
  var kind = field[2]
  if (kind === "bool") {
    state[prop] = typeof value === "boolean"
      ? value
      : (String(value).toLowerCase() === "on" || String(value) === "1" || String(value).toLowerCase() === "true")
  } else if (kind === "int") {
    var num = Number(value)
    if (!isNaN(num)) state[prop] = num
  } else {
    state[prop] = String(value)
  }
  broadcast()
}

function hasPendingWrite(key) {
  for (var i = 0; i < pendingCmds.length; i++) {
    if (cmdKey(pendingCmds[i]) === key) return true
  }
  return false
}

function enqueue(args, runner) {
  if (!leader) leader = runner
  if (running) {
    var slot = cmdKey(args)
    pendingCmds = pendingCmds.filter(function (c) { return cmdKey(c) !== slot })
    pendingCmds.push(args)
    return
  }
  if (!leader) return
  running = true
  leader.execCli(args)
}

function applySnapshot(raw) {
  var trimmed = String(raw || "").trim()
  if (!trimmed) return
  var data
  try {
    data = JSON.parse(trimmed)
  } catch (e) {
    return
  }
  if (!data || typeof data !== "object") return
  state.connected = Boolean(data.connected)
  state.deviceError = data.error ? String(data.error) : ""
  state.devicePath = data.device ? String(data.device) : ""
  state.deviceMessage = data.message ? String(data.message) : ""
  state.source = data.source ? String(data.source) : ""
  state.ranges = (data.ranges && typeof data.ranges === "object") ? data.ranges : defaultRanges
  state.storedOnly = Array.isArray(data.stored_only) ? data.stored_only : []
  state.notes = Array.isArray(data.notes) ? data.notes : []

  var st = data.state
  if (st && typeof st === "object") {
    for (var i = 0; i < FIELD_MAP.length; i++) {
      var key = FIELD_MAP[i][0]
      var prop = FIELD_MAP[i][1]
      var kind = FIELD_MAP[i][2]
      if (st[key] === undefined || st[key] === null) continue
      if (hasPendingWrite(key)) continue
      if (kind === "bool") state[prop] = Boolean(st[key])
      else if (kind === "int") state[prop] = Number(st[key])
      else state[prop] = String(st[key])
    }
  }
  broadcast()
}

function finishExec(raw) {
  running = false
  applySnapshot(raw)
  drainNext()
}

function finishError(message) {
  running = false
  state.deviceError = String(message || "camera-ctl failed")
  state.notes = []
  broadcast()
  drainNext()
}

function drainNext() {
  if (!leader || running || pendingCmds.length === 0) return
  var next = pendingCmds.shift()
  running = true
  leader.execCli(next)
}

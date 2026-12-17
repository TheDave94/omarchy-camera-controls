import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Store.js" as Store

Panel {
  id: root
  moduleName: "io.github.thedave94.camera-controls"
  ipcTarget: "io.github.thedave94.camera-controls"

  // Items inside the panel's lazily built content, null until it first opens.
  readonly property Item panelFlick: panel.loadedContent ? panel.loadedContent.panelFlick : null
  readonly property Item panelColumn: panel.loadedContent ? panel.loadedContent.panelColumn : null

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color background: bar ? bar.background : Commons.Color.background
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool previewMode: moduleName === "preview"

  readonly property string ctlPath: {
    var url = String(Qt.resolvedUrl("bin/camera-ctl"))
    if (url.indexOf("file://") === 0) url = url.slice(7)
    try { return decodeURIComponent(url) } catch (e) { return url }
  }

  property bool connected: false
  property string deviceError: ""
  property string devicePath: ""
  property string deviceMessage: ""
  property string source: ""
  property var ranges: ({
    brightness: { min: 0, max: 100, step: 1, default: 50 },
    sharpness: { min: 0, max: 100, step: 1, default: 50 },
    saturation: { min: 0, max: 100, step: 1, default: 50 },
    contrast: { min: 0, max: 100, step: 1, default: 50 },
    white_balance: { min: 2300, max: 6500, step: 1, default: 4500 },
    focus: { min: 300, max: 650, step: 1, default: 300 },
    zoom: { min: 100, max: 400, step: 1, default: 100 },
    tilt: { min: -36000, max: 36000, step: 3600, default: 0 },
    pan: { min: -36000, max: 36000, step: 3600, default: 0 }
  })
  property var storedOnly: []
  property var notes: []

  property string resolution: "1080P"
  property int fov: 95
  property int framePage: 0
  property int antiFlicker: 0
  property int antiFlickerHz: 60
  property bool hdr: false
  property string whiteBalanceMode: "auto"
  property int whiteBalanceK: 4500
  property string focusMode: "auto"
  property int focusValue: 300
  property int pickupMode: 0
  property int brightness: 50
  property int sharpness: 50
  property int saturation: 50
  property int contrast: 50
  property bool horizontalFlip: false
  property int zoom: 100
  property int tilt: 0
  property int pan: 0

  property string tab: "video"
  property bool cursorActive: false
  property string cursorRow: "tabs"

  readonly property bool interactive: connected || previewMode

  readonly property var cursorRows: {
    var rows = ["tabs"]
    if (tab === "video") {
      rows.push("resolution", "framePage")
      if (framePage === 0) {
        rows.push("fov")
      } else {
        rows.push("zoom", "tilt", "pan", "resetFrame")
      }
      rows.push("antiflicker")
      if (antiFlicker !== 0) rows.push("antiflicker_hz")
    } else if (tab === "image") {
      rows.push("brightness", "sharpness", "saturation", "contrast", "hdr", "wb_auto")
      if (whiteBalanceMode === "manual") rows.push("wb_k")
      rows.push("focus_auto")
      if (focusMode === "manual") rows.push("focus")
      rows.push("horizontal_flip", "resetImage")
    } else {
      rows.push("pickup")
    }
    rows.push("resetAll")
    return rows
  }
  onCursorRowsChanged: if (cursorRows.indexOf(cursorRow) < 0) cursorRow = cursorRows[0]

  function syncFromStore(st) {
    root.connected = st.connected
    root.deviceError = st.deviceError
    root.devicePath = st.devicePath
    root.deviceMessage = st.deviceMessage
    root.source = st.source
    root.ranges = st.ranges
    root.storedOnly = st.storedOnly
    root.notes = st.notes
    root.resolution = st.resolution
    root.fov = st.fov
    root.framePage = st.framePage
    root.antiFlicker = st.antiFlicker
    root.antiFlickerHz = st.antiFlickerHz
    root.hdr = st.hdr
    root.whiteBalanceMode = st.whiteBalanceMode
    root.whiteBalanceK = st.whiteBalanceK
    root.focusMode = st.focusMode
    root.focusValue = st.focusValue
    root.pickupMode = st.pickupMode
    root.brightness = st.brightness
    root.sharpness = st.sharpness
    root.saturation = st.saturation
    root.contrast = st.contrast
    root.horizontalFlip = st.horizontalFlip
    root.zoom = st.zoom
    root.tilt = st.tilt
    root.pan = st.pan
  }

  function execCli(args) {
    ctlProc.outBuf = ""
    ctlProc.errBuf = ""
    ctlProc.command = [root.ctlPath].concat(args)
    ctlProc.running = true
  }

  function refresh() {
    Store.enqueue(["status"], root)
  }

  function setFeature(key, value) {
    if (!root.interactive) return
    var arg = typeof value === "boolean" ? (value ? "on" : "off") : String(value)
    Store.setOptimistic(key, value)
    Store.enqueue(["set", key, arg], root)
  }

  function propForKey(key) {
    return Store.propForKey(key)
  }

  function stepNumber(key, delta, minVal, maxVal) {
    if (!root.interactive) return
    var prop = root.propForKey(key)
    var cur = Number(root[prop])
    var next = Math.max(minVal, Math.min(maxVal, cur + delta))
    if (next === cur) return
    root.setFeature(key, next)
  }

  function cycleOption(options, current, dx) {
    var idx = options.indexOf(String(current))
    if (idx < 0) idx = 0
    var next = Math.max(0, Math.min(options.length - 1, idx + dx))
    return options[next]
  }

  function setAutoWhiteBalance(auto) {
    root.setFeature("white_balance_mode", auto ? "auto" : "manual")
  }

  function setAutoFocus(auto) {
    root.setFeature("focus_mode", auto ? "auto" : "manual")
  }

  function toggleAntiFlicker() {
    if (root.antiFlicker !== 0) root.setFeature("anti_flicker", 0)
    else root.setFeature("anti_flicker", root.antiFlickerHz === 50 ? 50 : 60)
  }

  function resetImage() {
    if (!root.interactive) return
    Store.enqueue(["reset", "image"], root)
  }

  function resetFrame() {
    if (!root.interactive) return
    Store.enqueue(["reset", "frame"], root)
  }

  function resetAll() {
    if (!root.interactive) return
    Store.enqueue(["reset", "all"], root)
  }

  function nudgeTilt(direction) {
    var r = root.ranges.tilt
    var step = Math.max(1, r.step || 3600)
    root.setFeature("tilt", Math.max(r.min, Math.min(r.max, root.tilt + direction * step)))
  }

  function nudgePan(direction) {
    var r = root.ranges.pan
    var step = Math.max(1, r.step || 3600)
    root.setFeature("pan", Math.max(r.min, Math.min(r.max, root.pan + direction * step)))
  }

  function formatZoom(value) {
    return (Number(value) / 100).toFixed(2) + "x"
  }

  function formatDegrees(value) {
    var degrees = Number(value) / 3600
    return (degrees < 0 ? "-" : "+") + Math.abs(degrees).toFixed(2) + "°"
  }

  function storedNote() {
    var labels = {
      hdr: "Optimize Brightness",
      fov: "Field of view",
      pickup_mode: "Pick-Up Mode",
      horizontal_flip: "Horizontal flip",
      anti_flicker: "Anti-Flicker",
      white_balance: "White Balance",
      focus: "Focus",
      brightness: "Brightness",
      sharpness: "Sharpness",
      saturation: "Saturation",
      contrast: "Contrast Ratio",
      zoom: "Zoom",
      tilt: "Tilt",
      pan: "Pan"
    }
    var out = []
    for (var i = 0; i < root.storedOnly.length; i++) {
      var key = root.storedOnly[i]
      if (labels[key]) out.push(labels[key])
    }
    return out.join(", ")
  }

  function selectTab(name) {
    if (name !== "video" && name !== "image" && name !== "sound") return
    if (root.tab === name) return
    root.tab = name
    root.cursorRow = "tabs"
    if (root.panelFlick) root.panelFlick.contentY = 0
  }

  function setCursor(key) {
    root.cursorActive = true
    root.cursorRow = key
  }

  function ensureCursorVisible(item) {
    if (!item || !root.panelFlick || !root.panelColumn) return
    var maxY = Math.max(0, root.panelColumn.implicitHeight - root.panelFlick.height)
    if (maxY <= 0) return
    var margin = Style.space(6)
    var top = item.mapToItem(root.panelColumn, 0, 0).y
    var bottom = top + item.height
    if (top < root.panelFlick.contentY + margin) {
      root.panelFlick.contentY = Math.max(0, Math.min(maxY, top - margin))
    } else if (bottom > root.panelFlick.contentY + root.panelFlick.height - margin) {
      root.panelFlick.contentY = Math.max(0, Math.min(maxY, bottom + margin - root.panelFlick.height))
    }
  }

  function moveCursor(dy) {
    var rows = root.cursorRows
    var index = rows.indexOf(root.cursorRow)
    if (index < 0) index = 0
    root.cursorRow = rows[Math.max(0, Math.min(rows.length - 1, index + dy))]
    root.cursorActive = true
  }

  function adjustCursor(dx) {
    if (!root.interactive) return
    var tabs = ["video", "image", "sound"]
    switch (root.cursorRow) {
    case "tabs":
      root.selectTab(root.cycleOption(tabs, root.tab, dx))
      break
    case "framePage":
      root.setFeature("fov_mode", dx > 0 ? 1 : 0)
      break
    case "resolution":
      root.setFeature("resolution", root.cycleOption(["360P", "720P", "1080P", "2K"], root.resolution, dx))
      break
    case "fov":
      root.setFeature("fov", Number(root.cycleOption(["65", "78", "95"], String(root.fov), dx)))
      break
    case "antiflicker":
      if (root.antiFlicker === 0) {
        if (dx > 0) root.toggleAntiFlicker()
      } else {
        root.toggleAntiFlicker()
      }
      break
    case "antiflicker_hz":
      root.setFeature("anti_flicker", Number(root.cycleOption(["50", "60"], String(root.antiFlicker), dx)))
      break
    case "zoom":
      root.stepNumber("zoom", dx * 5, root.ranges.zoom.min, root.ranges.zoom.max)
      break
    case "tilt":
      root.stepNumber("tilt", dx * Math.max(1, root.ranges.tilt.step || 3600), root.ranges.tilt.min, root.ranges.tilt.max)
      break
    case "pan":
      root.stepNumber("pan", dx * Math.max(1, root.ranges.pan.step || 3600), root.ranges.pan.min, root.ranges.pan.max)
      break
    case "brightness":
      root.stepNumber("brightness", dx, root.ranges.brightness.min, root.ranges.brightness.max)
      break
    case "sharpness":
      root.stepNumber("sharpness", dx, root.ranges.sharpness.min, root.ranges.sharpness.max)
      break
    case "saturation":
      root.stepNumber("saturation", dx, root.ranges.saturation.min, root.ranges.saturation.max)
      break
    case "contrast":
      root.stepNumber("contrast", dx, root.ranges.contrast.min, root.ranges.contrast.max)
      break
    case "hdr":
      root.setFeature("hdr", dx > 0)
      break
    case "wb_auto":
      root.setAutoWhiteBalance(dx > 0)
      break
    case "wb_k":
      root.stepNumber("white_balance_k", dx * 50, root.ranges.white_balance.min, root.ranges.white_balance.max)
      break
    case "focus_auto":
      root.setAutoFocus(dx > 0)
      break
    case "focus":
      root.stepNumber("focus", dx * 5, root.ranges.focus.min, root.ranges.focus.max)
      break
    case "horizontal_flip":
      root.setFeature("horizontal_flip", dx > 0)
      break
    case "pickup":
      root.setFeature("pickup_mode", Number(root.cycleOption(["0", "90"], String(root.pickupMode), dx)))
      break
    }
  }

  function activateCursor() {
    if (!root.interactive) return
    switch (root.cursorRow) {
    case "tabs":
      var tabs = ["video", "image", "sound"]
      var idx = tabs.indexOf(root.tab)
      root.selectTab(tabs[(idx + 1) % tabs.length])
      break
    case "framePage":
      root.setFeature("fov_mode", root.framePage === 0 ? 1 : 0)
      break
    case "resolution":
      root.setFeature("resolution", root.cycleOption(["360P", "720P", "1080P", "2K"], root.resolution, 1))
      break
    case "fov":
      root.setFeature("fov", Number(root.cycleOption(["65", "78", "95"], String(root.fov), 1)))
      break
    case "antiflicker":
      root.toggleAntiFlicker()
      break
    case "antiflicker_hz":
      root.setFeature("anti_flicker", root.antiFlicker === 50 ? 60 : 50)
      break
    case "hdr":
      root.setFeature("hdr", !root.hdr)
      break
    case "wb_auto":
      root.setAutoWhiteBalance(root.whiteBalanceMode !== "auto")
      break
    case "focus_auto":
      root.setAutoFocus(root.focusMode !== "auto")
      break
    case "horizontal_flip":
      root.setFeature("horizontal_flip", !root.horizontalFlip)
      break
    case "pickup":
      root.setFeature("pickup_mode", Number(root.cycleOption(["0", "90"], String(root.pickupMode), 1)))
      break
    case "resetFrame":
      root.resetFrame()
      break
    case "resetImage":
      root.resetImage()
      break
    case "resetAll":
      root.resetAll()
      break
    }
  }

  Process {
    id: ctlProc
    property string outBuf: ""
    property string errBuf: ""
    stdout: SplitParser {
      onRead: function (line) { ctlProc.outBuf += line }
    }
    stderr: SplitParser {
      onRead: function (line) { ctlProc.errBuf += line }
    }
    onExited: function (code) {
      if (code === 0) {
        Store.finishExec(ctlProc.outBuf)
      } else {
        Store.finishError(ctlProc.errBuf || ctlProc.outBuf || ("camera-ctl exited " + code))
      }
    }
  }

  onOpenedChanged: {
    if (opened) {
      root.cursorActive = false
      root.cursorRow = "tabs"
      if (root.panelFlick) root.panelFlick.contentY = 0
      root.refresh()
    }
  }

  Component.onCompleted: {
    Store.register(root)
    if (Store.isLeader(root)) root.refresh()
    if (root.previewMode) Qt.callLater(function () { root.open() })
  }
  Component.onDestruction: Store.unregister(root)

  // ---- Bar ------------------------------------------------------------------

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰄀"
    tooltipText: root.connected
      ? ("Anker PowerConf C200 · " + root.devicePath)
      : "Anker PowerConf C200 · " + (root.deviceError !== "" ? "device error" : "not found")
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        root.toggle()
      } else if (mouseButton === Qt.RightButton) {
        root.refresh()
      }
    }
  }

  // ---- Layout metrics -------------------------------------------------------

  readonly property int rowInset: Style.space(6)
  readonly property int rowHeight: Style.space(30)
  readonly property int panelWidth: panel.fittedContentWidth(Style.space(400))
  readonly property int controlColumn: Math.round((panelWidth - rowInset * 2) * 0.6)

  // ---- Inline components ----------------------------------------------------

  component Txt: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Segmented: Row {
    id: seg

    property var options: []
    property string value: ""
    property bool hasCursor: false
    property real fontSize: Style.font.body
    property real padY: Style.space(4)
    readonly property int chipWidth: options.length > 0
      ? Math.floor((width - spacing * (options.length - 1)) / options.length)
      : 0

    signal picked(string value)
    signal chipHovered(int index)

    spacing: Style.spacing.sm

    Repeater {
      model: seg.options

      delegate: Button {
        required property var modelData
        required property int index
        width: index === seg.options.length - 1
          ? seg.width - (seg.chipWidth + seg.spacing) * index
          : seg.chipWidth
        text: modelData.label
        selected: modelData.value === seg.value
        hasCursor: seg.hasCursor && selected
        bordered: true
        horizontalPadding: Style.spacing.sm
        verticalPadding: seg.padY
        foreground: root.foreground
        background: root.background
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: seg.fontSize
        onClicked: seg.picked(modelData.value)
        onHovered: function (isHovered) { if (isHovered) seg.chipHovered(index) }
      }
    }
  }

  component SettingRow: CursorSurface {
    id: row

    property string rowKey: ""
    property string label: ""
    property string hint: ""
    property bool clickable: false
    property int controlWidth: root.controlColumn
    default property alias control: slot.data

    signal activated()

    width: parent ? parent.width : 0
    implicitHeight: root.rowHeight
    foreground: root.foreground
    accent: root.accent
    hasCursor: root.cursorActive && root.cursorRow === rowKey
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(row)

    MouseArea {
      anchors.fill: parent
      enabled: row.clickable
      cursorShape: row.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: row.activated()
    }

    Txt {
      anchors.left: parent.left
      anchors.leftMargin: root.rowInset
      anchors.right: slot.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      text: row.label
    }

    Item {
      id: slot
      anchors.right: parent.right
      anchors.rightMargin: root.rowInset
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: row.controlWidth
    }

    HoverHandler {
      id: rowHover
      onHoveredChanged: if (hovered) root.setCursor(row.rowKey)
    }

    PanelToolTip {
      visible: row.hint !== "" && rowHover.hovered
      text: row.hint
      fontFamily: root.fontFamily
    }
  }

  component SwitchRow: SettingRow {
    id: switchRow

    property bool checked: false

    clickable: true

    ToggleSwitch {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: switchRow.checked
      interactive: false
      trackHeight: Style.space(20)
      foreground: root.foreground
      accent: root.accent
    }
  }

  component SegmentedRow: SettingRow {
    id: segRow

    property alias options: rowSeg.options
    property alias value: rowSeg.value

    signal picked(string value)

    Segmented {
      id: rowSeg
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      fontSize: Style.font.bodySmall
      onPicked: function (v) { segRow.picked(v) }
      onChipHovered: root.setCursor(segRow.rowKey)
    }
  }

  component SliderRow: SettingRow {
    id: sliderRow

    property alias value: rowSlider.value
    property alias step: rowSlider.step
    property alias minimum: rowSlider.minimum
    property alias maximum: rowSlider.maximum
    property string valueText: ""
    readonly property alias liveValue: rowSlider.liveValue

    signal committed(real value)

    PanelSlider {
      id: rowSlider
      bar: root.bar
      anchors.left: parent.left
      anchors.right: rowValue.left
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      integer: true
      onReleased: function (v) { sliderRow.committed(Math.round(v)) }
    }

    Txt {
      id: rowValue
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(64)
      horizontalAlignment: Text.AlignRight
      text: sliderRow.valueText !== "" ? sliderRow.valueText : String(Math.round(rowSlider.liveValue))
      color: root.dim
      font.pixelSize: Style.font.caption
      font.bold: true
    }
  }

  component SectionTitle: PanelSectionHeader {
    foreground: root.foreground
    fontFamily: root.fontFamily
    bottomPadding: Style.space(4)
  }

  // ---- Panel ----------------------------------------------------------------

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: root.panelWidth
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(820))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias panelFlick: panelFlick
      property alias panelColumn: column
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onMoveRequested: function (dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) root.adjustCursor(dx)
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function (direction) { root.switchPanel(direction) }
      onTextKey: function (t) {
        if (t === "r" || t === "R") root.refresh()
        else if (t === "1" || t === "v" || t === "V") root.selectTab("video")
        else if (t === "2" || t === "i" || t === "I") root.selectTab("image")
        else if (t === "3" || t === "s" || t === "S") root.selectTab("sound")
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        enabled: root.interactive
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: panelFlick.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

        Column {
          id: column
          width: panelFlick.width
          spacing: Style.space(10)

          PanelHero {
            width: parent.width
            title: "Anker PowerConf C200"
            detail: root.connected ? "A3369" : ""
            meta: root.connected
              ? ("Connected · " + root.devicePath)
              : (root.deviceError !== "" ? "Device error" : "Camera not found")
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: "󰄀"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
            trailingControl: Component {
              PanelActionButton {
                id: resetAllHero
                iconText: "󰑐"
                tooltipText: "Reset all settings"
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                enabled: root.interactive
                onClicked: root.resetAll()
              }
            }
          }

          Txt {
            visible: root.deviceError !== "" || !root.connected
            width: parent.width
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: root.deviceError !== ""
              ? root.deviceError
              : (root.deviceMessage !== "" ? root.deviceMessage : "No Anker PowerConf C200 detected") + ". Plug in the camera and press r to refresh."
            color: root.deviceError !== "" ? root.urgent : root.dim
            font.pixelSize: Style.font.caption
          }

          Txt {
            visible: root.notes.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: "Device note: " + root.notes.join(" · ")
            color: root.urgent
            font.pixelSize: Style.font.caption
          }

          Segmented {
            id: tabSeg
            x: root.rowInset
            width: parent.width - root.rowInset * 2
            padY: Style.spacing.controlPaddingY
            hasCursor: root.cursorActive && root.cursorRow === "tabs"
            value: root.tab
            options: [
              { value: "video", label: "Video" },
              { value: "image", label: "Image" },
              { value: "sound", label: "Sound" }
            ]
            onPicked: function (v) { root.selectTab(v) }
            onChipHovered: root.setCursor("tabs")
            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(tabSeg)
          }

          PanelSeparator { foreground: root.foreground }

          // ---- Video tab ------------------------------------------------------
          Column {
            visible: root.tab === "video"
            width: parent.width
            spacing: Style.space(4)

            SectionTitle { text: "Video" }

            SegmentedRow {
              rowKey: "resolution"
              label: "Resolution"
              hint: "Frame size sent to the camera"
              value: root.resolution
              options: [
                { value: "360P", label: "360P" },
                { value: "720P", label: "720P" },
                { value: "1080P", label: "1080P" },
                { value: "2K", label: "2K" }
              ]
              onPicked: function (v) { root.setFeature("resolution", v) }
            }

            SectionTitle { text: "Angle & Frame" }

            Row {
              x: root.rowInset
              width: parent.width - root.rowInset * 2
              spacing: Style.spacing.sm

              Segmented {
                id: framePageSeg
                width: root.framePage === 1 ? parent.width - resetFrameBtn.width - parent.spacing : parent.width
                padY: Style.space(4)
                fontSize: Style.font.bodySmall
                hasCursor: root.cursorActive && root.cursorRow === "framePage"
                value: String(root.framePage)
                options: [
                  { value: "0", label: "Field of view" },
                  { value: "1", label: "Frame & Zoom" }
                ]
                onPicked: function (v) { root.setFeature("fov_mode", Number(v)) }
                onChipHovered: root.setCursor("framePage")
                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(framePageSeg)
              }

              PanelActionButton {
                id: resetFrameBtn
                visible: root.framePage === 1
                hasCursor: root.cursorActive && root.cursorRow === "resetFrame"
                iconText: "󰑐"
                tooltipText: "Reset angle & frame"
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                onClicked: root.resetFrame()
                onHovered: function (isHovered) { if (isHovered) root.setCursor("resetFrame") }
                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(resetFrameBtn)
              }
            }

            SegmentedRow {
              visible: root.framePage === 0
              rowKey: "fov"
              label: "Field of view"
              hint: "Choose how wide the camera looks"
              value: String(root.fov)
              options: [
                { value: "65", label: "65°" },
                { value: "78", label: "78°" },
                { value: "95", label: "95°" }
              ]
              onPicked: function (v) { root.setFeature("fov", Number(v)) }
            }

            Column {
              visible: root.framePage === 1
              width: parent.width
              spacing: Style.space(2)

              Item {
                width: parent.width
                implicitHeight: dpad.height + Style.space(6)

                Item {
                  id: dpad
                  width: Style.space(30) + Style.space(6) + Style.space(86) + Style.space(6) + Style.space(30)
                  height: Style.space(30) + Style.space(52) + Style.space(30)
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(3)

                  component ArrowButton: PanelActionButton {
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    bordered: true
                    size: Style.space(30)
                    fontSize: Style.font.bodySmall
                  }

                  ArrowButton {
                    iconText: "▲"
                    tooltipText: "Tilt up 1°"
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    onClicked: root.nudgeTilt(1)
                  }

                  Row {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Style.space(6)

                    Item {
                      width: Style.space(30)
                      height: Style.space(52)
                      ArrowButton {
                        iconText: "◀"
                        tooltipText: "Pan left 1°"
                        anchors.centerIn: parent
                        onClicked: root.nudgePan(-1)
                      }
                    }

                    Item {
                      width: Style.space(86)
                      height: Style.space(52)

                      Column {
                        anchors.centerIn: parent
                        width: parent.width
                        spacing: 1

                        Txt {
                          width: parent.width
                          horizontalAlignment: Text.AlignHCenter
                          text: "T " + root.formatDegrees(root.tilt)
                          color: root.dim
                          font.pixelSize: Style.font.caption
                          font.bold: true
                        }

                        Txt {
                          width: parent.width
                          horizontalAlignment: Text.AlignHCenter
                          text: "P " + root.formatDegrees(root.pan)
                          color: root.dim
                          font.pixelSize: Style.font.caption
                          font.bold: true
                        }
                      }
                    }

                    Item {
                      width: Style.space(30)
                      height: Style.space(52)
                      ArrowButton {
                        iconText: "▶"
                        tooltipText: "Pan right 1°"
                        anchors.centerIn: parent
                        onClicked: root.nudgePan(1)
                      }
                    }
                  }

                  ArrowButton {
                    iconText: "▼"
                    tooltipText: "Tilt down 1°"
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    onClicked: root.nudgeTilt(-1)
                  }
                }
              }

              SliderRow {
                id: zoomRow
                rowKey: "zoom"
                label: "Zoom"
                hint: "1.00x – 4.00x"
                value: root.zoom
                minimum: root.ranges.zoom.min
                maximum: root.ranges.zoom.max
                step: root.ranges.zoom.step
                valueText: root.formatZoom(zoomRow.liveValue)
                onCommitted: function (v) { root.setFeature("zoom", v) }
              }

              SliderRow {
                id: tiltRow
                rowKey: "tilt"
                label: "Tilt"
                hint: "Frame offset up/down; step 1°"
                value: root.tilt
                minimum: root.ranges.tilt.min
                maximum: root.ranges.tilt.max
                step: root.ranges.tilt.step
                valueText: root.formatDegrees(tiltRow.liveValue)
                onCommitted: function (v) { root.setFeature("tilt", v) }
              }

              SliderRow {
                id: panRow
                rowKey: "pan"
                label: "Pan"
                hint: "Frame offset left/right; step 1°"
                value: root.pan
                minimum: root.ranges.pan.min
                maximum: root.ranges.pan.max
                step: root.ranges.pan.step
                valueText: root.formatDegrees(panRow.liveValue)
                onCommitted: function (v) { root.setFeature("pan", v) }
              }

              Txt {
                x: root.rowInset
                width: parent.width - root.rowInset * 2
                text: "Arrows or sliders move the frame; step 1°"
                color: root.dim
                font.pixelSize: Style.font.caption
                elide: Text.ElideNone
                wrapMode: Text.WordWrap
              }
            }

            SectionTitle { text: "Anti-Flicker" }

            SwitchRow {
              rowKey: "antiflicker"
              label: "Anti-Flicker"
              hint: "Stop banding under mains lights"
              checked: root.antiFlicker !== 0
              onActivated: root.toggleAntiFlicker()
            }

            SegmentedRow {
              visible: root.antiFlicker !== 0
              rowKey: "antiflicker_hz"
              label: "Frequency"
              value: String(root.antiFlicker)
              options: [
                { value: "50", label: "50 Hz" },
                { value: "60", label: "60 Hz" }
              ]
              onPicked: function (v) { root.setFeature("anti_flicker", Number(v)) }
            }
          }

          // ---- Image tab ------------------------------------------------------
          Column {
            visible: root.tab === "image"
            width: parent.width
            spacing: Style.space(4)

            SectionTitle { text: "Picture" }

            SliderRow {
              id: brightnessRow
              rowKey: "brightness"
              label: "Brightness"
              value: root.brightness
              minimum: root.ranges.brightness.min
              maximum: root.ranges.brightness.max
              step: root.ranges.brightness.step
              onCommitted: function (v) { root.setFeature("brightness", v) }
            }

            SliderRow {
              id: sharpnessRow
              rowKey: "sharpness"
              label: "Sharpness"
              value: root.sharpness
              minimum: root.ranges.sharpness.min
              maximum: root.ranges.sharpness.max
              step: root.ranges.sharpness.step
              onCommitted: function (v) { root.setFeature("sharpness", v) }
            }

            SliderRow {
              id: saturationRow
              rowKey: "saturation"
              label: "Saturation"
              value: root.saturation
              minimum: root.ranges.saturation.min
              maximum: root.ranges.saturation.max
              step: root.ranges.saturation.step
              onCommitted: function (v) { root.setFeature("saturation", v) }
            }

            SliderRow {
              id: contrastRow
              rowKey: "contrast"
              label: "Contrast Ratio"
              value: root.contrast
              minimum: root.ranges.contrast.min
              maximum: root.ranges.contrast.max
              step: root.ranges.contrast.step
              onCommitted: function (v) { root.setFeature("contrast", v) }
            }

            SectionTitle { text: "Image" }

            SwitchRow {
              rowKey: "hdr"
              label: "Optimize Brightness"
              hint: "Balance bright and dark areas (stored on Linux)"
              checked: root.hdr
              onActivated: root.setFeature("hdr", !root.hdr)
            }

            SwitchRow {
              rowKey: "wb_auto"
              label: "Auto White Balance"
              hint: "Show the color temperature slider only when off"
              checked: root.whiteBalanceMode === "auto"
              onActivated: root.setAutoWhiteBalance(root.whiteBalanceMode !== "auto")
            }

            SliderRow {
              id: wbRow
              visible: root.whiteBalanceMode === "manual"
              rowKey: "wb_k"
              label: "Color temperature"
              hint: root.ranges.white_balance.min + " K – " + root.ranges.white_balance.max + " K"
              value: root.whiteBalanceK
              minimum: root.ranges.white_balance.min
              maximum: root.ranges.white_balance.max
              step: root.ranges.white_balance.step
              valueText: Math.round(wbRow.liveValue) + " K"
              onCommitted: function (v) { root.setFeature("white_balance_k", v) }
            }

            SwitchRow {
              rowKey: "focus_auto"
              label: "Auto Focus"
              hint: "Show the focus slider only when off"
              checked: root.focusMode === "auto"
              onActivated: root.setAutoFocus(root.focusMode !== "auto")
            }

            SliderRow {
              id: focusRow
              visible: root.focusMode === "manual"
              rowKey: "focus"
              label: "Manual focus"
              hint: root.ranges.focus.min + " – " + root.ranges.focus.max
              value: root.focusValue
              minimum: root.ranges.focus.min
              maximum: root.ranges.focus.max
              step: root.ranges.focus.step
              valueText: String(Math.round(focusRow.liveValue))
              onCommitted: function (v) { root.setFeature("focus", v) }
            }

            SwitchRow {
              rowKey: "horizontal_flip"
              label: "Horizontal Flip"
              checked: root.horizontalFlip
              onActivated: root.setFeature("horizontal_flip", !root.horizontalFlip)
            }

            Button {
              id: resetImageBtn
              x: root.rowInset
              width: parent.width - root.rowInset * 2
              text: "Reset image settings"
              bordered: true
              hasCursor: root.cursorActive && root.cursorRow === "resetImage"
              foreground: root.foreground
              background: root.background
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.resetImage()
              onHovered: function (isHovered) { if (isHovered) root.setCursor("resetImage") }
              onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(resetImageBtn)
            }
          }

          // ---- Sound tab ------------------------------------------------------
          Column {
            visible: root.tab === "sound"
            width: parent.width
            spacing: Style.space(4)

            SectionTitle { text: "Sound" }

            SegmentedRow {
              rowKey: "pickup"
              label: "Pick-Up Mode"
              hint: "How the microphone array listens around the room"
              value: String(root.pickupMode)
              options: [
                { value: "0", label: "360° room" },
                { value: "90", label: "90° front" }
              ]
              onPicked: function (v) { root.setFeature("pickup_mode", Number(v)) }
            }

            Txt {
              x: root.rowInset
              width: parent.width - root.rowInset * 2
              text: "Pick-up mode is a vendor UVC extension control; on Linux it is stored with the other settings."
              color: root.dim
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              elide: Text.ElideNone
            }
          }

          PanelSeparator { foreground: root.foreground }

          Button {
            id: resetAllBtn
            x: root.rowInset
            width: parent.width - root.rowInset * 2
            text: "Reset all settings"
            bordered: true
            hasCursor: root.cursorActive && root.cursorRow === "resetAll"
            foreground: root.foreground
            background: root.background
            accent: root.accent
            fontFamily: root.fontFamily
            onClicked: root.resetAll()
            onHovered: function (isHovered) { if (isHovered) root.setCursor("resetAll") }
            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(resetAllBtn)
          }

          Txt {
            visible: root.connected && root.storedNote() !== ""
            x: root.rowInset
            width: parent.width - root.rowInset * 2
            text: "Saved only on Linux (no standard V4L2 control): " + root.storedNote()
            color: root.dim
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
          }
        }
      }
    }
  }
}

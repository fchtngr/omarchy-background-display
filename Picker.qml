import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Layout.js" as Layout
import "PickerModel.js" as PickerModel

// Integrated background picker overlay:
// - Left/Right (or click/wheel): browse wallpapers
// - Up/Down (or F): cycle Fill / Fit (indicated by carets above & below the preview)
// - Always-visible mode settings directly beneath the preview with keycap hints
// - Collection-level Auto-cycle control separated cleanly in the top-right corner
Item {
  id: root

  // Injected by omarchy-shell.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property var service: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string backgroundLink: stateHome + "/omarchy/current/background"
  readonly property string pluginDir: manifest && manifest.__sourceDir
    ? String(manifest.__sourceDir).replace(/\/$/, "")
    : String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "")

  property bool opened: false
  property bool imagesLoaded: false
  property bool layoutSettled: false
  property bool neighborImagesEnabled: false
  property int renderedFrames: 0
  property int requestSerial: 0
  property int selectedIndex: 0
  property var imageArray: []
  property string backgroundRows: ""
  property bool openPending: false
  property int rowsGeneration: 0
  property string currentBackgroundPath: ""
  property string initialSelection: ""

  // Settings & display targeting: edits stay in `draftConfig` while the picker
  // is open and are only written to `store` (updating the desktop) on Apply.
  property var draftConfig: Layout.normalize({})
  readonly property var config: draftConfig
  readonly property color foreground: Commons.Color.popups.text
  readonly property color dim: Qt.darker(foreground, 1.38)
  readonly property string fontFamily: Style.font.family
  readonly property color dimColor: Commons.Color.background
  readonly property color selectedBorder: Commons.Color.imagePicker.selectedBorder
  readonly property color unselectedBorder: Commons.Color.imagePicker.unselectedBorder

  readonly property string barEdge: service && service.barEdge
    ? String(service.barEdge)
    : (shell && shell.barConfig && shell.barConfig.position ? String(shell.barConfig.position) : "top")
  readonly property int barSize: barEdge === "left" || barEdge === "right"
    ? Style.bar.sizeVertical : Style.bar.sizeHorizontal

  readonly property string activeScreenName: panel.targetScreen
    ? panel.targetScreen.name
    : (panel.screen ? panel.screen.name : "")
  readonly property var activeScreenObj: {
    var name = editedDisplay || activeScreenName
    for (var i = 0; i < Quickshell.screens.length; i++)
      if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
    return Quickshell.screens.length ? Quickshell.screens[0] : null
  }
  readonly property bool multipleDisplays: Quickshell.screens.length > 1
  property string target: ""
  readonly property string editedDisplay: multipleDisplays ? target : ""
  readonly property var shownAppearance: Layout.appearanceFor(config, editedDisplay || activeScreenName)
  readonly property bool isFit: shownAppearance.mode === "fit"
  readonly property string activeStyle: PickerModel.styleOf(shownAppearance)

  // Collection-level cycling state.
  property real fallbackChangedAt: 0
  readonly property real changedAt: service && service.changedAt > 0 ? service.changedAt : fallbackChangedAt
  property real now: Date.now()
  readonly property real nextChangeAt: Layout.nextChange(config, changedAt)
  readonly property string nextIn: nextChangeAt ? Layout.duration(nextChangeAt - now) : ""
  property int lastHours: 4
  onConfigChanged: if (config.cycleHours > 0) lastHours = config.cycleHours

  // Edge color sampling for whichever wallpaper is currently highlighted.
  property var sampledEdges: ({})
  property var edgeQueue: []
  readonly property string highlightedPath: currentPath()
  readonly property bool highlightedVideo: Util.isVideoPath(highlightedPath)
  readonly property color highlightedImageColor: edgeColorFor(highlightedPath)

  // Color picker handoff (temporarily hides overlay while hyprpicker runs).
  property string picking: ""
  property string pickingDisplay: ""
  property string pickingSelectedPath: ""
  property var pickingAppearance: ({})
  property bool reopenAfterPick: false

  // Carousel geometry: expanded preview matches the target display's aspect ratio.
  property int sliceWidth: 108
  property int sliceSpacing: -30
  property int skewOffset: 28
  readonly property var previewBox: PickerModel.previewGeometry(
    activeScreenObj ? activeScreenObj.width : 1920,
    activeScreenObj ? activeScreenObj.height : 1080,
    panel.width,
    panel.height,
    skewOffset
  )
  readonly property int expandedWidth: previewBox.expandedWidth
  readonly property int expandedHeight: previewBox.expandedHeight
  readonly property int sliceHeight: previewBox.sliceHeight
  readonly property int previewRadius: Math.max(1, Math.min(16, Math.ceil((panel.width - expandedWidth) / (2 * (sliceWidth + sliceSpacing))) + 1))
  onPreviewRadiusChanged: updateVisibleItems()

  property real wheelAccum: 0

  // ---- Lifecycle hooks invoked by omarchy-shell ----

  function open(payload) {
    var args = {}
    if (payload) {
      try { args = JSON.parse(payload) || {} } catch (e) { args = {} }
    }
    now = Date.now()
    if (!args.keepDraft) {
      draftConfig = Layout.normalize(store.settings)
      target = multipleDisplays ? activeScreenName : ""
    }
    if (args.style) {
      var stylePatch = PickerModel.patchForStyle(String(args.style), shownAppearance)
      draftConfig = Layout.withAppearance(draftConfig, editedDisplay, stylePatch)
    }

    if (backgroundRows) {
      openRows()
    } else {
      openPending = true
    }
    refreshCurrentBackground()
    refreshBackgroundRows()
  }

  function close() {
    cancel()
  }

  // ---- Carousel state & navigation ----

  function openRows() {
    requestSerial += 1
    layoutSettled = false
    renderedFrames = 0
    wheelAccum = 0
    loadRows(backgroundRows, true)
  }

  function loadRows(rows, reveal) {
    var newImages = PickerModel.loadRows(rows)
    var wantedPath = pickingSelectedPath || currentBackgroundPath
    var nextIndex = PickerModel.indexForSelectedImage(newImages, wantedPath)
    pickingSelectedPath = ""
    selectedIndex = nextIndex
    neighborImagesEnabled = false
    imageArray = newImages
    imagesLoaded = true
    if (!initialSelection) initialSelection = currentPath()
    updateVisibleItems()
    Qt.callLater(enableNeighborsWhenReady)

    if (reveal !== false) {
      opened = true
      revealWhenSettled(requestSerial)
    }
  }

  function currentPath() {
    if (imageArray.length === 0 || selectedIndex < 0 || selectedIndex >= imageArray.length) return ""
    return imageArray[selectedIndex].filePath
  }

  function focusCarousel() {
    if (root.opened && root.imagesLoaded && root.layoutSettled)
      carousel.forceActiveFocus()
  }

  function revealWhenSettled(serial) {
    Qt.callLater(function() {
      if (serial === root.requestSerial) root.maybeReveal()
    })
  }

  function allPreviewsSettled() {
    if (!opened || !imagesLoaded || layoutSettled || imageArray.length === 0 || imageCards.count === 0) return false
    for (var i = 0; i < imageCards.count; i++) {
      var item = imageCards.itemAt(i)
      if (!item || !item.previewSettled) return false
    }
    return true
  }

  function settleReveal() {
    if (!opened || !imagesLoaded || layoutSettled || imageArray.length === 0) return
    layoutSettled = true
    focusCarousel()
  }

  function maybeReveal() {
    if (!allPreviewsSettled() || renderedFrames < 2) return
    Qt.callLater(function() {
      if (root.allPreviewsSettled() && root.renderedFrames >= 2) root.settleReveal()
    })
  }

  function select(index, immediate) {
    if (imageArray.length === 0) return
    if (index < 0) index = 0
    else if (index >= imageArray.length) index = imageArray.length - 1
    if (index === selectedIndex && immediate !== true) return
    selectedIndex = index
  }

  function stepSelection(direction) {
    if (imageArray.length === 0) return
    select((selectedIndex + direction + imageArray.length) % imageArray.length)
  }

  function updateVisibleItems() {
    var window = previewHold.held ? PickerModel.visibleWindow(imageArray.length, selectedIndex, previewRadius) : []
    PickerModel.syncWindow(visibleImages, window)
  }

  function enableNeighborsWhenReady() {
    for (var i = 0; i < imageCards.count; i++) {
      var item = imageCards.itemAt(i)
      if (item && item.selected && item.previewReady) neighborImagesEnabled = true
    }
  }

  function applySelected() {
    var path = currentPath()
    store.save(draftConfig)
    opened = false
    if (path && path !== currentBackgroundPath) {
      currentBackgroundPath = path
      Util.execArgv(["omarchy-theme-bg-set", path])
    }
  }

  function cancel() {
    openPending = false
    opened = false
  }

  // ---- Appearance & cycling draft mutations (applied on Enter / click) ----

  function updateDraft(patch) {
    var next = JSON.parse(JSON.stringify(draftConfig))
    for (var key in patch) next[key] = patch[key]
    draftConfig = Layout.normalize(next)
  }

  function setAppearance(patch) {
    var options = Layout.appearance(shownAppearance)
    for (var key in patch) options[key] = patch[key]
    draftConfig = Layout.withAppearance(draftConfig, editedDisplay, options)
  }

  function stepStyle(direction) {
    var next = PickerModel.nextStyle(activeStyle, direction)
    setAppearance(PickerModel.patchForStyle(next, shownAppearance))
  }

  function toggleFrame() {
    if (!isFit) {
      setAppearance({ mode: "fit", frame: true })
      return
    }
    setAppearance({ frame: !shownAppearance.frame })
  }

  function toggleAvoidBar() {
    if (!isFit) return
    setAppearance({ avoidBar: !shownAppearance.avoidBar })
  }

  function stepSpacing(delta) {
    if (!isFit) return
    var next = Math.max(0, Math.min(Layout.MAX_SPACING, shownAppearance.spacing + delta))
    if (next !== shownAppearance.spacing) setAppearance({ spacing: next })
  }

  function clearColor(key) {
    var patch = {}
    patch[key] = ""
    setAppearance(patch)
  }

  function setCycle(on) {
    updateDraft({ cycleHours: on ? lastHours : 0 })
  }

  function nextBackgroundNow() {
    if (service && typeof service.cycle === "function") service.cycle()
    else Quickshell.execDetached(["omarchy-theme-bg-next"])
  }

  function pickColor(key) {
    picking = key
    pickingDisplay = editedDisplay
    pickingSelectedPath = currentPath()
    pickingAppearance = Layout.appearance(shownAppearance)
    reopenAfterPick = true
    opened = false
    if (!pickerProc.running) pickerProc.running = true
  }

  function edgeColorFor(path) {
    if (!path) return Commons.Color.background
    if (service && service.edgeColors && service.edgeColors[path]) return service.edgeColors[path]
    if (sampledEdges[path]) return sampledEdges[path]
    return Commons.Color.background
  }

  function requestEdgeSample(path) {
    if (!opened || !path || Util.isVideoPath(path)) return
    if (!Layout.needsImageColor(config)) return
    if (service && service.edgeColors && service.edgeColors[path] !== undefined) return
    if (sampledEdges[path] !== undefined || edgeQueue.indexOf(path) !== -1) return
    edgeQueue = edgeQueue.concat([path])
    probeNextEdge()
  }

  function probeNextEdge() {
    if (edgeProbe.running || edgeQueue.length === 0 || !pluginDir) return
    edgeProbe.path = edgeQueue[0]
    edgeProbe.command = [pluginDir + "/sample-edge-color", edgeProbe.path]
    edgeProbe.running = true
  }

  // ---- Background rows & current wallpaper discovery ----

  function refreshBackgroundRows() {
    if (backgroundRowsProc.running) { backgroundRowsProc.queued = true; return }
    backgroundRowsProc.activeGeneration = rowsGeneration
    backgroundRowsProc.running = true
  }

  function refreshCurrentBackground() {
    if (currentBackgroundProc.running) { currentBackgroundProc.queued = true; return }
    currentBackgroundProc.activeGeneration = rowsGeneration
    currentBackgroundProc.running = true
  }

  function updateBackgroundRows(rows) {
    var changed = rows !== backgroundRows
    backgroundRows = rows

    if (openPending) {
      openPending = false
      if (rows) {
        openRows()
      } else {
        Util.execDetached("omarchy-notification-send \"$(omarchy-i18n theme.noBackground)\" -t 2000")
      }
    } else if (changed && opened) {
      if (rows) {
        loadRows(rows, false)
      } else {
        opened = false
        Util.execDetached("omarchy-notification-send \"$(omarchy-i18n theme.noBackground)\" -t 2000")
      }
    }
  }

  onOpenedChanged: {
    wheelAccum = 0
    if (opened) {
      now = Date.now()
      requestEdgeSample(highlightedPath)
    } else {
      layoutSettled = false
      renderedFrames = 0
      initialSelection = ""
    }
  }
  onSelectedIndexChanged: {
    updateVisibleItems()
    requestEdgeSample(highlightedPath)
  }
  onShownAppearanceChanged: requestEdgeSample(highlightedPath)

  SettingsStore {
    id: store
  }

  PreviewHold {
    id: previewHold
    active: root.opened
    onHeldChanged: {
      if (!held) root.neighborImagesEnabled = false
      root.updateVisibleItems()
      if (held) Qt.callLater(root.enableNeighborsWhenReady)
    }
  }

  ListModel { id: visibleImages }

  Timer {
    interval: 15000
    running: root.opened && root.config.cycleHours > 0
    repeat: true
    onTriggered: root.now = Date.now()
  }

  FileView {
    id: themeNameFile
    path: root.stateHome + "/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: {
      reload()
      root.rowsGeneration += 1
      root.backgroundRows = ""
      root.currentBackgroundPath = ""
      root.initialSelection = ""
      if (root.openPending || root.opened) {
        root.refreshBackgroundRows()
        root.refreshCurrentBackground()
      }
    }
  }

  Process {
    id: backgroundRowsProc
    property bool queued: false
    property int activeGeneration: 0
    command: [root.omarchyPath + "/bin/omarchy-theme-bg-switcher", "--print-rows"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (backgroundRowsProc.activeGeneration !== root.rowsGeneration) return
        root.updateBackgroundRows(String(text || "").trim())
      }
    }
    onExited: {
      if (queued) {
        queued = false
        activeGeneration = root.rowsGeneration
        running = true
      }
    }
  }

  Process {
    id: currentBackgroundProc
    property bool queued: false
    property int activeGeneration: 0
    command: ["bash", "-c", 'readlink -f "$1"; stat -c %Y "$1"', "probe", root.backgroundLink]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (currentBackgroundProc.activeGeneration !== root.rowsGeneration) return
        var lines = String(text || "").trim().split("\n")
        var resolved = String(lines[0] || "").trim()
        var seconds = parseInt(lines[1], 10)
        if (seconds > 0) root.fallbackChangedAt = seconds * 1000
        if (!resolved) return
        root.currentBackgroundPath = resolved
        if (root.opened && root.currentPath() === root.initialSelection) {
          var nextIdx = PickerModel.indexForSelectedImage(root.imageArray, resolved)
          root.select(nextIdx, true)
          root.initialSelection = root.currentPath()
        }
      }
    }
    onExited: {
      if (queued) {
        queued = false
        activeGeneration = root.rowsGeneration
        running = true
      }
    }
  }

  Process {
    id: edgeProbe
    property string path: ""
    stdout: StdioCollector { id: edgeProbeOut }
    onExited: function(exitCode) {
      var value = String(edgeProbeOut.text || "").trim().toUpperCase()
      var known = Object.assign({}, root.sampledEdges)
      known[path] = exitCode === 0 && /^#[0-9A-F]{6}$/.test(value) ? value : ""
      root.sampledEdges = known
      root.edgeQueue = root.edgeQueue.filter(function(q) { return q !== edgeProbe.path })
      root.probeNextEdge()
    }
  }

  Process {
    id: pickerProc
    command: ["hyprpicker", "-a"]
    stdout: StdioCollector { id: pickerOut }
    onExited: function(exitCode) {
      var value = String(pickerOut.text || "").trim()
      if (exitCode === 0 && /^#[0-9A-Fa-f]{6}$/.test(value) && root.picking) {
        var patch = Layout.appearance(root.pickingAppearance)
        patch[root.picking] = value
        if (root.picking === "backgroundColor") patch.background = "color"
        root.draftConfig = Layout.withAppearance(root.draftConfig, root.pickingDisplay, patch)
      }
      var shouldReopen = root.reopenAfterPick
      root.picking = ""
      root.reopenAfterPick = false
      if (shouldReopen) root.open(JSON.stringify({ keepDraft: true }))
    }
  }

  // ---- Overlay UI ----

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: root.imagesLoaded ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-background-picker"

    MouseArea {
      anchors.fill: parent
      enabled: root.opened && root.imagesLoaded
      onClicked: root.cancel()
    }

    FrameAnimation {
      running: root.opened && !root.layoutSettled && root.renderedFrames < 2
      onTriggered: {
        root.renderedFrames += 1
        root.maybeReveal()
      }
    }

    Timer {
      interval: 400
      running: root.opened && root.imagesLoaded && !root.layoutSettled && root.imageArray.length > 0
      onTriggered: root.settleReveal()
    }

    // ---------- Collection-level Auto-cycle bar (single box, top center) ----------
    BorderSurface {
      id: cycleBar
      visible: root.opened && root.imagesLoaded && root.imageArray.length > 0
      opacity: root.layoutSettled ? 1 : 0
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.topMargin: (root.barEdge === "top" ? root.barSize : 0) + Style.space(14)
      z: 200
      color: Util.alpha(Commons.Color.popups.background, 0.92)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.borderWidth)
      radius: Style.cornerRadius
      implicitWidth: cycleRow.implicitWidth + Style.space(24)
      implicitHeight: Math.max(Style.space(34), cycleRow.implicitHeight + Style.space(10))

      Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      MouseArea { anchors.fill: parent; onClicked: {} }

      Row {
        id: cycleRow
        anchors.centerIn: parent
        spacing: Style.space(8)

        Row {
          spacing: Style.space(5)
          anchors.verticalCenter: parent.verticalCenter

          DockText {
            text: "󰑖"
            color: root.config.cycleHours > 0 ? Commons.Color.accent : root.dim
            font.pixelSize: Style.font.body
            anchors.verticalCenter: parent.verticalCenter
          }
          DockText {
            text: "Auto-cycle"
            color: root.config.cycleHours > 0 ? root.foreground : root.dim
            font.pixelSize: Style.font.caption
            font.weight: root.config.cycleHours > 0 ? Font.DemiBold : Font.Normal
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        ToggleSwitch {
          checked: root.config.cycleHours > 0
          foreground: root.foreground
          anchors.verticalCenter: parent.verticalCenter
          onToggled: root.setCycle(!checked)
        }

        KeyCap { label: "C" }

        Hairline { visible: root.config.cycleHours > 0 }

        Row {
          visible: root.config.cycleHours > 0
          spacing: Style.space(2)
          anchors.verticalCenter: parent.verticalCenter

          Chip {
            text: "−"
            horizontalPad: Style.space(5)
            tooltipText: "Decrease interval"
            onClicked: root.updateDraft({ cycleHours: Math.max(Layout.MIN_HOURS, root.config.cycleHours - 1) })
          }
          Item {
            implicitWidth: cycleHoursVal.implicitWidth + Style.space(8)
            implicitHeight: Style.space(22)
            anchors.verticalCenter: parent.verticalCenter

            DockText {
              id: cycleHoursVal
              anchors.centerIn: parent
              text: "Every " + root.config.cycleHours + "h"
              font.pixelSize: Style.font.caption
            }
            WheelHandler {
              acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
              onWheel: function(event) {
                if (event.angleDelta.y !== 0) {
                  var delta = event.angleDelta.y > 0 ? 1 : -1
                  root.updateDraft({ cycleHours: Math.max(Layout.MIN_HOURS, Math.min(Layout.MAX_HOURS, root.config.cycleHours + delta)) })
                }
              }
            }
          }
          Chip {
            text: "+"
            horizontalPad: Style.space(5)
            tooltipText: "Increase interval"
            onClicked: root.updateDraft({ cycleHours: Math.min(Layout.MAX_HOURS, root.config.cycleHours + 1) })
          }
        }

        Hairline { visible: root.config.cycleHours > 0 }

        Chip {
          visible: root.config.cycleHours > 0
          text: "Shuffle"
          keyHint: "S"
          active: root.config.shuffle
          tooltipText: root.config.shuffle ? "Shuffled order (S)" : "Sequential order (S)"
          onClicked: root.updateDraft({ shuffle: !root.config.shuffle })
        }

        Hairline { visible: root.config.cycleHours > 0 }

        Chip {
          visible: root.config.cycleHours > 0
          text: "Next 󰒭"
          tooltipText: "Switch to next background now"
          onClicked: root.nextBackgroundNow()
        }

        DockText {
          visible: root.config.cycleHours > 0 && root.nextIn !== ""
          text: "in " + root.nextIn
          color: root.dim
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }

    // ---------- Main centered stage: Title/Caret + Carousel + Caret + Pills ----------
    Item {
      id: stage
      visible: root.opened && root.imagesLoaded && root.imageArray.length > 0
      opacity: root.layoutSettled ? 1 : 0
      anchors.fill: parent

      Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      // Keep the carousel vertically rock-steady when switching Fill <-> Fit · Blur <-> Fit · Color.
      readonly property real carouselY: Math.max(
        (root.barEdge === "top" ? root.barSize : 0) + Style.space(96),
        Math.round((height - root.expandedHeight) / 2 - Style.space(12))
      )

      // ---------- Floating style title (Omarchy ImagePicker typography) ----------
      Text {
        id: styleTitle
        anchors.bottom: topCaret.top
        anchors.bottomMargin: Style.space(2)
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: PickerModel.styleLabel(root.activeStyle)
        color: Commons.Color.imagePicker.text
        style: Text.Outline
        styleColor: Util.alpha(root.dimColor, 0.72)
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.weight: Font.DemiBold
        z: 150

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.stepStyle(1)
        }
      }

      // ---------- Top accent caret (Up steps Fill <- Blur <- Color) ----------
      ModeCaret {
        id: topCaret
        anchors.bottom: carousel.top
        anchors.bottomMargin: Style.space(4)
        anchors.horizontalCenter: parent.horizontalCenter
        glyph: "󰅃"
        direction: -1
        tooltipText: PickerModel.styleLabel(PickerModel.nextStyle(root.activeStyle, -1)) + " (↑)"
        z: 150
      }

      // ---------- Skewed filmstrip carousel ----------
      Item {
        id: carousel
        y: stage.carouselY
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.expandedWidth + 13 * (root.sliceWidth + root.sliceSpacing)
        height: root.expandedHeight
        clip: false
        focus: true

        readonly property real itemStep: root.sliceWidth + root.sliceSpacing
        readonly property real previewX: (width - root.expandedWidth) / 2
        readonly property bool mirrored: LayoutMirroring.enabled

        WheelHandler {
          enabled: root.opened && root.layoutSettled && root.imageArray.length > 1
          acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
          onWheel: function(event) {
            var delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
              ? event.angleDelta.x : event.angleDelta.y
            root.wheelAccum += delta
            if (Math.abs(root.wheelAccum) >= 90) {
              root.stepSelection(root.wheelAccum > 0 ? -1 : 1)
              root.wheelAccum = 0
            }
          }
        }

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (!root.layoutSettled) {
            if (event.key === Qt.Key_Escape) {
              root.cancel()
              event.accepted = true
            }
            return
          }
          if (event.key === Qt.Key_Escape) {
            root.cancel()
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.applySelected()
            event.accepted = true
          } else if (Util.readingKey(event) === Qt.Key_Left || (event.key === Qt.Key_Tab && event.modifiers & Qt.ShiftModifier) || event.key === Qt.Key_Backtab) {
            root.stepSelection(-1)
            event.accepted = true
          } else if (Util.readingKey(event) === Qt.Key_Right || event.key === Qt.Key_Tab) {
            root.stepSelection(1)
            event.accepted = true
          } else if (event.key === Qt.Key_Up) {
            root.stepStyle(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_Down) {
            root.stepStyle(1)
            event.accepted = true
          } else if (event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_F) {
              root.stepStyle(1)
              event.accepted = true
            } else if (event.key === Qt.Key_A && root.activeStyle === "color") {
              root.setAppearance({ background: "image", backgroundColor: "" })
              event.accepted = true
            } else if (event.key === Qt.Key_R) {
              root.toggleFrame()
              event.accepted = true
            } else if (event.key === Qt.Key_K) {
              root.toggleAvoidBar()
              event.accepted = true
            } else if (event.key === Qt.Key_C) {
              root.setCycle(root.config.cycleHours <= 0)
              event.accepted = true
            } else if (event.key === Qt.Key_S && root.config.cycleHours > 0) {
              root.updateDraft({ shuffle: !root.config.shuffle })
              event.accepted = true
            } else if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal) {
              root.stepSpacing(4)
              event.accepted = true
            } else if (event.key === Qt.Key_Minus) {
              root.stepSpacing(-4)
              event.accepted = true
            }
          }
        }

        Repeater {
          id: imageCards
          model: visibleImages
          onCountChanged: root.maybeReveal()

          delegate: Item {
            id: item
            required property int imageIndex
            required property int relativeIndex

            readonly property var imageData: root.imageArray[imageIndex]
            readonly property string filePath: imageData ? imageData.filePath : ""
            readonly property string fileName: imageData ? imageData.fileName : ""
            readonly property string thumbnailPath: imageData ? imageData.thumbnailPath : ""

            readonly property bool selected: imageIndex === root.selectedIndex
            readonly property bool video: Util.isVideoPath(filePath)
            readonly property string previewSourcePath: video ? thumbnailPath : filePath
            readonly property bool fittedPreview: selected && !video && root.isFit
            readonly property bool previewReady: image.status === Image.Ready || image.status === Image.Error
            readonly property bool previewSettled: !previewSourcePath || previewReady
            onPreviewSettledChanged: if (previewSettled) root.maybeReveal()
            onSelectedChanged: if (selected && previewReady) root.neighborImagesEnabled = true

            readonly property real readingX: selected
              ? carousel.previewX
              : (relativeIndex < 0
                ? carousel.previewX + relativeIndex * carousel.itemStep
                : carousel.previewX + root.expandedWidth + root.sliceSpacing + (relativeIndex - 1) * carousel.itemStep)
            x: carousel.mirrored ? carousel.width - readingX - width : readingX
            width: selected ? root.expandedWidth : root.sliceWidth
            height: selected ? root.expandedHeight : root.sliceHeight
            y: selected ? 0 : (root.expandedHeight - root.sliceHeight) / 2
            z: selected ? 100 : 50 - Math.min(Math.abs(relativeIndex), 40)

            readonly property real skAbs: Math.abs(root.skewOffset)
            readonly property real topLeft: root.skewOffset >= 0 ? skAbs : 0
            readonly property real topRight: root.skewOffset >= 0 ? width : width - skAbs
            readonly property real bottomRight: root.skewOffset >= 0 ? width - skAbs : width
            readonly property real bottomLeft: root.skewOffset >= 0 ? 0 : skAbs

            readonly property real safeWidth: Math.max(1, width - 2 * skAbs)
            readonly property real previewRatio: root.activeScreenObj && root.activeScreenObj.width > 0
              ? safeWidth / root.activeScreenObj.width
              : safeWidth / 1920
            readonly property var fitRect: Layout.placement(
              root.shownAppearance,
              safeWidth, height,
              image.implicitWidth, image.implicitHeight,
              root.barEdge, root.barSize,
              previewRatio
            )

            Item {
              id: maskShape
              anchors.fill: parent
              visible: false
              layer.enabled: root.opened

              Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                  fillColor: "white"
                  strokeColor: "transparent"
                  startX: item.topLeft; startY: 0
                  PathLine { x: item.topRight; y: 0 }
                  PathLine { x: item.bottomRight; y: item.height }
                  PathLine { x: item.bottomLeft; y: item.height }
                  PathLine { x: item.topLeft; y: 0 }
                }
              }
            }

            Item {
              anchors.fill: parent
              layer.enabled: maskShape.layer.enabled
              layer.smooth: true
              layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: maskShape
                maskThresholdMin: 0.3
                maskSpreadAtMin: 0.3
              }

              Rectangle {
                anchors.fill: parent
                color: !item.fittedPreview ? root.dimColor
                  : root.shownAppearance.background === "image" ? root.edgeColorFor(item.filePath)
                  : root.shownAppearance.background === "color" ? (root.shownAppearance.backgroundColor || Commons.Color.background)
                  : Commons.Color.background
              }

              Item {
                anchors.fill: parent
                visible: item.fittedPreview && root.shownAppearance.background === "blur" && image.status === Image.Ready
                opacity: 0.35
                layer.enabled: visible
                layer.smooth: true
                layer.effect: MultiEffect {
                  autoPaddingEnabled: false
                  blurEnabled: true
                  blur: 0.65
                  blurMax: 32
                }

                Image {
                  anchors.fill: parent
                  source: parent.visible ? image.source : ""
                  sourceSize.width: Math.ceil(root.expandedWidth / 6)
                  sourceSize.height: Math.ceil(root.expandedHeight / 6)
                  fillMode: Image.PreserveAspectCrop
                  asynchronous: true
                  cache: false
                  smooth: true
                }
              }

              Image {
                id: image
                readonly property int maxDecode: Math.ceil(Math.max(root.expandedWidth, root.expandedHeight) * Screen.devicePixelRatio)
                x: item.fittedPreview ? item.skAbs + item.fitRect.x : 0
                y: item.fittedPreview ? item.fitRect.y : 0
                width: item.fittedPreview ? item.fitRect.width : parent.width
                height: item.fittedPreview ? item.fitRect.height : parent.height
                source: previewHold.held && (item.selected || root.neighborImagesEnabled) && item.previewSourcePath
                  ? Util.fileUrl(item.previewSourcePath) : ""
                sourceSize.width: maxDecode
                sourceSize.height: maxDecode
                fillMode: item.fittedPreview ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                opacity: status === Image.Ready ? 1 : 0
                onStatusChanged: if (item.selected && (status === Image.Ready || status === Image.Error)) root.neighborImagesEnabled = true
              }

              Rectangle {
                readonly property real borderLine: Math.max(1, Layout.FRAME_BORDER * item.previewRatio)
                visible: item.fittedPreview && root.shownAppearance.frame && image.status === Image.Ready
                x: image.x - borderLine
                y: image.y - borderLine
                width: image.width + 2 * borderLine
                height: image.height + 2 * borderLine
                color: "transparent"
                border.color: root.shownAppearance.frameColor || Commons.Color.accent
                border.width: borderLine
              }

              Rectangle {
                anchors.fill: parent
                color: Util.alpha(root.dimColor, item.selected ? 0 : 0.42)
              }
            }

            Shape {
              anchors.fill: parent
              antialiasing: true
              preferredRendererType: Shape.CurveRenderer
              ShapePath {
                fillColor: "transparent"
                strokeColor: item.selected ? root.selectedBorder : root.unselectedBorder
                strokeWidth: item.selected ? 3 : 1
                startX: item.topLeft; startY: 0
                PathLine { x: item.topRight; y: 0 }
                PathLine { x: item.bottomRight; y: item.height }
                PathLine { x: item.bottomLeft; y: item.height }
                PathLine { x: item.topLeft; y: 0 }
              }
            }

            MouseArea {
              anchors.fill: parent
              enabled: root.layoutSettled
              cursorShape: Qt.PointingHandCursor
              onClicked: item.selected ? root.applySelected() : root.select(item.imageIndex)
            }
          }
        }
      }

      // ---------- Bottom accent caret (Down steps Fill -> Blur -> Color) ----------
      ModeCaret {
        id: bottomCaret
        anchors.top: carousel.bottom
        anchors.topMargin: Style.space(4)
        anchors.horizontalCenter: parent.horizontalCenter
        glyph: "󰅀"
        direction: 1
        tooltipText: PickerModel.styleLabel(PickerModel.nextStyle(root.activeStyle, 1)) + " (↓)"
        z: 150
      }

      // ---------- Independent floating setting pills ----------
      Column {
        id: hudDock
        visible: root.isFit || root.multipleDisplays
        anchors.top: bottomCaret.bottom
        anchors.topMargin: Style.space(8)
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(8)
        z: 150

        Row {
          id: pillStrip
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(8)

          // Multi-display target pill (only when >1 screen).
          FloatingPill {
            visible: root.multipleDisplays

            Chip {
              text: root.target || root.activeScreenName || "Display"
              active: root.target !== ""
              onClicked: root.target = root.target || root.activeScreenName
            }
            Chip {
              text: "All"
              active: root.target === ""
              onClicked: root.target = ""
            }
          }

          // Backdrop color pill (Color style only).
          FloatingPill {
            visible: root.activeStyle === "color"
            spacing: Style.space(6)

            Chip {
              text: "Auto"
              keyHint: "A"
              active: root.shownAppearance.background === "image"
              tooltipText: "Automatically extend wallpaper edge color (A)"
              onClicked: root.setAppearance({ background: "image", backgroundColor: "" })
            }

            ColorSwatch {
              swatchColor: root.shownAppearance.background === "image"
                ? root.highlightedImageColor
                : (root.shownAppearance.backgroundColor || Commons.Color.background)
              tooltipText: root.shownAppearance.background === "image"
                ? "Auto edge color · click to pick custom"
                : "Custom backdrop · click to pick, right-click for Auto"
              onLeftClicked: root.pickColor("backgroundColor")
              onRightClicked: root.setAppearance({ background: "image", backgroundColor: "" })
            }

            Chip {
              visible: root.shownAppearance.background === "color" && root.shownAppearance.backgroundColor !== ""
              text: root.shownAppearance.backgroundColor
              tooltipText: "Pick another backdrop color"
              onClicked: root.pickColor("backgroundColor")
            }
          }

          // Frame + Theme / custom color swatch pill (Blur & Color styles).
          FloatingPill {
            visible: root.isFit
            spacing: Style.space(5)

            Chip {
              text: "Frame"
              keyHint: "R"
              active: root.shownAppearance.frame
              tooltipText: "Toggle frame border (R)"
              onClicked: root.toggleFrame()
            }

            Hairline { visible: root.shownAppearance.frame }

            Chip {
              visible: root.shownAppearance.frame
              text: "Theme"
              active: root.shownAppearance.frameColor === ""
              tooltipText: "Use primary theme accent color"
              onClicked: root.clearColor("frameColor")
            }

            ColorSwatch {
              visible: root.shownAppearance.frame
              swatchColor: root.shownAppearance.frameColor || Commons.Color.accent
              tooltipText: root.shownAppearance.frameColor === ""
                ? "Theme accent · click to pick custom color"
                : "Custom frame (" + root.shownAppearance.frameColor + ") · click to pick, right-click for Theme"
              onLeftClicked: root.pickColor("frameColor")
              onRightClicked: root.clearColor("frameColor")
            }
          }

          // Spacing stepper pill (Blur & Color styles).
          FloatingPill {
            visible: root.isFit
            spacing: Style.space(2)

            Chip {
              text: "−"
              horizontalPad: Style.space(5)
              tooltipText: "Decrease spacing (Shift: −8)"
              onClickedWithModifiers: function(mods) {
                root.stepSpacing((mods & Qt.ShiftModifier) ? -8 : -1)
              }
            }
            Item {
              implicitWidth: spacingVal.implicitWidth + Style.space(6)
              implicitHeight: Style.space(22)
              anchors.verticalCenter: parent.verticalCenter

              DockText {
                id: spacingVal
                anchors.centerIn: parent
                text: root.shownAppearance.spacing + "px"
                font.pixelSize: Style.font.caption
              }
              WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function(event) {
                  if (event.angleDelta.y !== 0) root.stepSpacing(event.angleDelta.y > 0 ? 4 : -4)
                }
              }
            }
            Chip {
              text: "+"
              horizontalPad: Style.space(5)
              tooltipText: "Increase spacing (Shift: +8)"
              onClickedWithModifiers: function(mods) {
                root.stepSpacing((mods & Qt.ShiftModifier) ? 8 : 1)
              }
            }
            KeyCap { label: "−+" }
          }

          // Bar clearance pill (Blur & Color styles).
          FloatingPill {
            visible: root.isFit

            Chip {
              text: "Bar"
              keyHint: "K"
              active: root.shownAppearance.avoidBar
              tooltipText: "Keep clear of bar (K)"
              onClicked: root.toggleAvoidBar()
            }
          }
        }

        // Multi-display layout map (only when >1 screen).
        FloatingPill {
          visible: root.multipleDisplays
          anchors.horizontalCenter: parent.horizontalCenter

          DisplayMap {
            width: Math.max(Style.space(320), pillStrip.implicitWidth - Style.space(16))
          }
        }
      }
    }
  }

  // ---- Inline components ----

  component FloatingPill: BorderSurface {
    id: pill
    default property alias content: pillBody.data
    property real spacing: Style.space(4)
    color: Util.alpha(Commons.Color.popups.background, 0.84)
    borderSpec: Border.flat(Util.alpha(root.foreground, 0.14), 1)
    radius: Style.cornerRadius
    implicitWidth: pillBody.implicitWidth + Style.space(12)
    implicitHeight: Math.max(Style.space(32), pillBody.implicitHeight + Style.space(8))

    MouseArea { anchors.fill: parent; onClicked: {} }

    Row {
      id: pillBody
      anchors.centerIn: parent
      spacing: pill.spacing
    }
  }

  component ModeCaret: Item {
    id: caret
    property string glyph: "󰅃"
    property int direction: 1
    property string tooltipText: ""

    width: Style.space(48)
    height: Style.space(26)

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: caret.glyph
      color: Commons.Color.accent
      opacity: caretMouse.containsMouse ? 1.0 : 0.85
      scale: caretMouse.containsMouse ? 1.15 : 1.0
      style: Text.Outline
      styleColor: Util.alpha(root.dimColor, 0.8)
      font.family: root.fontFamily
      font.pixelSize: Style.font.display

      Behavior on opacity { NumberAnimation { duration: Style.duration(110) } }
      Behavior on scale { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
    }

    MouseArea {
      id: caretMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.stepStyle(caret.direction)
    }

    PanelToolTip {
      visible: caret.tooltipText !== "" && caretMouse.containsMouse
      text: caret.tooltipText
    }
  }

  component DockText: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
  }

  component Hairline: Rectangle {
    width: 1
    height: Style.space(14)
    color: Util.alpha(root.foreground, 0.14)
    anchors.verticalCenter: parent.verticalCenter
  }

  component KeyCap: Rectangle {
    property string label: ""
    implicitWidth: Math.max(Style.space(15), capText.implicitWidth + Style.space(7))
    implicitHeight: capText.implicitHeight + Style.space(2)
    radius: Math.max(2, Style.cornerRadius - 2)
    color: Util.alpha(root.foreground, 0.08)
    border.width: 1
    border.color: Util.alpha(root.foreground, 0.18)
    anchors.verticalCenter: parent.verticalCenter

    Text {
      id: capText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: parent.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
    }
  }

  component Chip: Rectangle {
    id: chip
    property string text: ""
    property string keyHint: ""
    property string tooltipText: ""
    property bool active: false
    property real horizontalPad: Style.space(8)
    property real verticalPad: Style.space(4)

    signal clicked()
    signal clickedWithModifiers(int modifiers)

    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    implicitWidth: chipRow.implicitWidth + horizontalPad * 2
    implicitHeight: chipRow.implicitHeight + verticalPad * 2
    radius: Math.max(2, Style.cornerRadius - 2)
    color: active
      ? Style.selectedFillFor(root.foreground, Commons.Color.accent)
      : chipMouse.containsMouse ? Style.hoverFillFor(root.foreground, Commons.Color.accent) : "transparent"

    Behavior on color { ColorAnimation { duration: Style.duration(110) } }

    Row {
      id: chipRow
      anchors.centerIn: parent
      spacing: Style.space(5)

      Text {
        textFormat: Text.PlainText
        text: chip.text
        color: chip.active ? Commons.Color.accent : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.weight: chip.active ? Font.DemiBold : Font.Normal
        anchors.verticalCenter: parent.verticalCenter
      }

      KeyCap {
        visible: chip.keyHint !== ""
        label: chip.keyHint
      }
    }

    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        chip.clicked()
        chip.clickedWithModifiers(mouse.modifiers)
      }
    }

    PanelToolTip {
      visible: chip.tooltipText !== "" && chipMouse.containsMouse
      text: chip.tooltipText
    }
  }

  component ColorSwatch: Rectangle {
    id: swatch
    property color swatchColor: Commons.Color.accent
    property string tooltipText: ""

    signal leftClicked()
    signal rightClicked()

    width: Style.space(16)
    height: width
    radius: Math.max(2, Style.cornerRadius - 2)
    color: swatchColor
    border.width: swatchMouse.containsMouse ? 2 : 1
    border.color: swatchMouse.containsMouse ? Commons.Color.accent : Util.alpha(root.foreground, 0.45)
    anchors.verticalCenter: parent.verticalCenter

    MouseArea {
      id: swatchMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) swatch.rightClicked()
        else swatch.leftClicked()
      }
    }

    PanelToolTip {
      visible: swatch.tooltipText !== "" && swatchMouse.containsMouse
      text: swatch.tooltipText
    }
  }

  component DisplayMap: Item {
    id: map

    readonly property var screens: Quickshell.screens
    readonly property var bounds: {
      var x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
      for (var i = 0; i < screens.length; i++) {
        var s = screens[i]
        x0 = Math.min(x0, s.x); y0 = Math.min(y0, s.y)
        x1 = Math.max(x1, s.x + s.width); y1 = Math.max(y1, s.y + s.height)
      }
      return screens.length ? { x: x0, y: y0, width: x1 - x0, height: y1 - y0 } : { x: 0, y: 0, width: 16, height: 9 }
    }
    readonly property real gap: Style.space(4)
    readonly property real factor: Math.min(width / bounds.width, Style.space(96) / bounds.height)
    implicitHeight: Math.round(bounds.height * factor)

    Repeater {
      model: map.screens

      Item {
        id: tile
        required property var modelData
        readonly property string name: modelData.name
        readonly property bool edited: root.editedDisplay === name || (root.multipleDisplays && root.editedDisplay === "")
        x: Math.round((modelData.x - map.bounds.x) * map.factor + (map.width - map.bounds.width * map.factor) / 2) + map.gap / 2
        y: Math.round((modelData.y - map.bounds.y) * map.factor) + map.gap / 2
        width: Math.round(modelData.width * map.factor) - map.gap
        height: Math.round(modelData.height * map.factor) - map.gap

        Thumb {
          anchors.fill: parent
          path: root.highlightedVideo ? "" : root.highlightedPath
          appearance: Layout.appearanceFor(root.config, tile.name)
          ratio: width / tile.modelData.width
          barEdge: root.barEdge
          barSize: root.barSize
          imageColor: root.highlightedImageColor
        }

        Rectangle {
          anchors.fill: parent
          color: "transparent"
          border.width: tile.edited ? 2 : 1
          border.color: tile.edited ? Commons.Color.accent : Util.alpha(root.foreground, 0.3)
        }

        Text {
          text: tile.name
          textFormat: Text.PlainText
          color: root.foreground
          style: Text.Outline
          styleColor: Commons.Color.background
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.margins: Style.space(4)
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.target = tile.name
        }
      }
    }
  }
}

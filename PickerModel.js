// Pure JS carousel model for Picker.qml: parses `omarchy-theme-bg-switcher --print-rows`,
// computes display-matched preview geometry, and maintains the visible slice window.

function loadRows(rows) {
  var images = []
  var seen = {}
  var lines = String(rows || "").split("\n")

  for (var i = 0; i < lines.length; i++) {
    var row = lines[i]
    if (!row) continue

    var columns = row.split("\t")
    var path = columns[0]
    if (!path) continue

    var fileName = path.split("/").pop()
    if (seen[fileName]) continue
    seen[fileName] = true

    images.push({
      filePath: path,
      fileName: fileName,
      thumbnailPath: columns[1] || path
    })
  }

  return images
}

function indexForSelectedImage(images, selectedImage) {
  var values = Array.isArray(images) ? images : []
  for (var i = 0; i < values.length; i++) {
    if (values[i].filePath === selectedImage) return i
  }
  return 0
}

function visibleWindow(count, selectedIndex, radius) {
  if (count <= 0) return []
  var pos = Math.max(0, Math.min(count - 1, selectedIndex))
  var items = []
  for (var i = Math.max(0, pos - radius); i < Math.min(count, pos + radius + 1); i++) {
    items.push({ imageIndex: i, relativeIndex: i - pos })
  }
  return items
}

function syncWindow(model, items) {
  var wanted = {}
  for (var i = 0; i < items.length; i++) wanted[items[i].imageIndex] = true
  for (var i = model.count - 1; i >= 0; i--) {
    if (!wanted[model.get(i).imageIndex]) model.remove(i)
  }
  for (var i = 0; i < items.length; i++) {
    var existing = i
    while (existing < model.count && model.get(existing).imageIndex !== items[i].imageIndex) existing++
    if (existing === model.count) {
      model.insert(i, items[i])
    } else {
      if (existing !== i) model.move(existing, i, 1)
      model.setProperty(i, "relativeIndex", items[i].relativeIndex)
    }
  }
}

var STYLES = ["fill", "blur", "color"]

function styleOf(appearance) {
  if (!appearance || appearance.mode !== "fit") return "fill"
  return appearance.background === "blur" ? "blur" : "color"
}

function styleLabel(style) {
  if (style === "blur") return "Fit · Blur"
  if (style === "color") return "Fit · Color"
  return "Fill"
}

function nextStyle(currentStyle, direction) {
  var idx = STYLES.indexOf(currentStyle)
  if (idx === -1) idx = 0
  var step = direction < 0 ? -1 : 1
  return STYLES[(idx + step + STYLES.length) % STYLES.length]
}

function patchForStyle(targetStyle, currentAppearance) {
  if (targetStyle === "fill") return { mode: "fill" }
  if (targetStyle === "blur") return { mode: "fit", background: "blur" }
  var hasCustom = !!(currentAppearance && currentAppearance.backgroundColor)
  return { mode: "fit", background: hasCustom ? "color" : "image" }
}

// Sizes the expanded preview card so its unclipped interior matches the target
// display's aspect ratio (32:9 ultrawide, 16:9, portrait, etc.), while leaving
// space for neighboring slices and the integrated bottom control bar.
function previewGeometry(screenW, screenH, panelW, panelH, skewOffset) {
  var sw = screenW > 0 ? screenW : 1920
  var sh = screenH > 0 ? screenH : 1080
  var pw = panelW > 0 ? panelW : sw
  var ph = panelH > 0 ? panelH : sh
  var sk = Math.abs(skewOffset || 0)

  var maxInnerW = Math.max(240, Math.min(Math.round(pw * 0.56) - 2 * sk, 1440))
  var maxInnerH = Math.max(220, Math.min(Math.round(ph * 0.46), 480))
  var scale = Math.min(maxInnerW / sw, maxInnerH / sh)
  var innerWidth = Math.max(160, Math.round(sw * scale))
  var innerHeight = Math.max(160, Math.round(sh * scale))
  var expandedWidth = innerWidth + 2 * sk
  var expandedHeight = innerHeight
  var sliceHeight = Math.round(expandedHeight * 0.91)
  return {
    innerWidth: innerWidth,
    innerHeight: innerHeight,
    expandedWidth: expandedWidth,
    expandedHeight: expandedHeight,
    sliceHeight: sliceHeight
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    loadRows: loadRows,
    indexForSelectedImage: indexForSelectedImage,
    visibleWindow: visibleWindow,
    syncWindow: syncWindow,
    styleOf: styleOf,
    styleLabel: styleLabel,
    nextStyle: nextStyle,
    patchForStyle: patchForStyle,
    previewGeometry: previewGeometry
  }
}

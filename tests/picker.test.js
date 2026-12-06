const test = require("node:test")
const assert = require("node:assert/strict")
const PickerModel = require("../PickerModel.js")

test("loadRows deduplicates by filename and keeps thumbnail column", () => {
  const rows = [
    "/a/one.jpg\t/cache/one.png",
    "/b/two.webp",
    "/c/one.jpg\t/cache/dup.png",
    ""
  ].join("\n")
  assert.deepEqual(PickerModel.loadRows(rows), [
    { filePath: "/a/one.jpg", fileName: "one.jpg", thumbnailPath: "/cache/one.png" },
    { filePath: "/b/two.webp", fileName: "two.webp", thumbnailPath: "/b/two.webp" }
  ])
})

test("visibleWindow centers around selection and clamps at edges", () => {
  assert.deepEqual(PickerModel.visibleWindow(5, 0, 2), [
    { imageIndex: 0, relativeIndex: 0 },
    { imageIndex: 1, relativeIndex: 1 },
    { imageIndex: 2, relativeIndex: 2 }
  ])
  assert.deepEqual(PickerModel.visibleWindow(5, 2, 1), [
    { imageIndex: 1, relativeIndex: -1 },
    { imageIndex: 2, relativeIndex: 0 },
    { imageIndex: 3, relativeIndex: 1 }
  ])
})

test("vertical styles cycle fill <-> blur <-> color and preserve custom color", () => {
  assert.equal(PickerModel.styleOf({ mode: "fill", background: "blur" }), "fill")
  assert.equal(PickerModel.styleOf({ mode: "fit", background: "blur" }), "blur")
  assert.equal(PickerModel.styleOf({ mode: "fit", background: "image" }), "color")
  assert.equal(PickerModel.styleOf({ mode: "fit", background: "color" }), "color")

  assert.equal(PickerModel.styleLabel("fill"), "Fill")
  assert.equal(PickerModel.styleLabel("blur"), "Fit · Blur")
  assert.equal(PickerModel.styleLabel("color"), "Fit · Color")

  assert.equal(PickerModel.nextStyle("fill", 1), "blur")
  assert.equal(PickerModel.nextStyle("blur", 1), "color")
  assert.equal(PickerModel.nextStyle("color", 1), "fill")
  assert.equal(PickerModel.nextStyle("fill", -1), "color")

  assert.deepEqual(PickerModel.patchForStyle("color", { backgroundColor: "" }), { mode: "fit", background: "image" })
  assert.deepEqual(PickerModel.patchForStyle("color", { backgroundColor: "#112233" }), { mode: "fit", background: "color" })
})

test("previewGeometry preserves monitor aspect ratio across ultrawide, 16:9, and portrait", () => {
  const dqhd = PickerModel.previewGeometry(5120, 1440, 5120, 1440, 28)
  assert.equal(dqhd.innerWidth, 1440)
  assert.equal(dqhd.innerHeight, 405)
  assert.equal(dqhd.expandedWidth, 1496)
  assert.ok(Math.abs(dqhd.innerWidth / dqhd.innerHeight - 5120 / 1440) < 0.02)

  const fhd = PickerModel.previewGeometry(1920, 1080, 1920, 1080, 28)
  assert.ok(Math.abs(fhd.innerWidth / fhd.innerHeight - 16 / 9) < 0.02)

  const portrait = PickerModel.previewGeometry(1440, 2560, 1440, 2560, 28)
  assert.ok(Math.abs(portrait.innerWidth / portrait.innerHeight - 9 / 16) < 0.02)
})

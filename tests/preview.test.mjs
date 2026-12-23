import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"

// Width, height and number of frames, from the blocks a GIF is made of.
function gif(b) {
  const table = flags => flags & 0x80 ? 3 * 2 ** ((flags & 7) + 1) : 0
  let at = 13 + table(b[10]), frames = 0
  while (b[at] !== 0x3b) {
    if (b[at] === 0x2c) {
      frames++
      at += 11 + table(b[at + 9])
    } else {
      assert.equal(b[at], 0x21)
      at += 2
    }
    while (b[at] !== 0) at += b[at] + 1
    at++
  }
  return { width: b.readUInt16LE(6), height: b.readUInt16LE(8), frames }
}

test("preview.gif is within what the Marketplace takes: 300 frames and 120 megapixels in all", () => {
  const { width, height, frames } = gif(fs.readFileSync(new URL("../preview.gif", import.meta.url)))
  assert.ok(frames > 1 && frames <= 300, `${frames} frames`)
  assert.ok(width * height * frames <= 120_000_000, `${width * height * frames} pixels`)
})

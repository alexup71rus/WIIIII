const assert = require('node:assert/strict')
const { setTimeout: delay } = require('node:timers/promises')
const { send } = require('./control.cjs')

module.exports = async function smoke(main, overlayReady, root) {
  async function command(...args) {
    const result = await send(root, args)
    assert.equal(result.ok, true, JSON.stringify(result))
    return result
  }
  const list = await command('list')
  assert.equal(list.gestures.length, 24)
  assert.equal(Object.keys(list.parameters).length, 32)
  assert.equal((await command('status')).model, 'Arch-chan')
  await command('dance')
  await delay(350)
  const image = await main.webContents.capturePage({ x: 40, y: 70, width: 490, height: 530 })
  const pixels = image.toBitmap()
  let dark = 0
  for (let i = 0; i < pixels.length; i += 4) {
    if (pixels[i + 3] && pixels[i] + pixels[i + 1] + pixels[i + 2] < 420) dark++
  }
  assert.ok(dark > 1000, 'Avatar missing from preview, dark pixels: ' + dark)
  await command('overlay', 'on')
  for (let i = 0; !overlayReady() && i < 80; i++) await delay(100)
  assert.ok(overlayReady(), 'Overlay failed to draw')
  await command('stop')
  assert.equal((await command('status')).running, false)
  await command('start')
  if (process.env.WIIIII_PACKS) {
    const path = require('node:path')
    const models = require('./models.cjs')
    const folder = path.join(root, 'Models', 'v1')
    for (const item of models.library(folder).filter(item => item.url)) {
      const file = path.join(process.env.WIIIII_PACKS, path.basename(item.url))
      models.install(item.id, require('node:fs').readFileSync(file), folder)
      await command('model', item.id)
      assert.equal(Object.keys((await command('list')).parameters).length, item.id === 'radium' ? 69 : 71)
    }
    await command('model', 'arch')
  }
  console.log('WIIIII smoke OK', process.platform, process.arch, dark)
}

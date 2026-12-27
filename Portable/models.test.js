import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import models from './models.cjs'
import control from './control.cjs'

function temp(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'wiiiii-'))
  t.after(() => fs.rmSync(root, { recursive: true, force: true }))
  return root
}
test('Arch works offline, optional characters stay available as previews', t => {
  const folder = temp(t)
  assert.deepEqual(models.library(folder).map(x => x.installed), [true, false, false])
  const data = models.load('arch', folder)
  assert.equal(data.moc.subarray(0, 4).toString(), 'MOC3')
  assert.ok(data.clips['Hello 1'])
  assert.ok(data.expressions['Mouse.exp3.json'])
  assert.throws(() => models.load('../foo', folder))
  assert.throws(() => models.install('radium', Buffer.from('broken zip'), folder))
  assert.deepEqual(fs.readdirSync(folder), [])
})
test('custom export cannot reference files outside its own folder', t => {
  const root = temp(t)
  const file = path.join(root, 'custom', 'my.model3.json')
  fs.mkdirSync(path.dirname(file))
  fs.writeFileSync(path.join(root, 'outside'), 'test')
  fs.writeFileSync(file, JSON.stringify({ Version: 3, FileReferences: { Moc: '../outside', Textures: ['texture.png'] } }))
  assert.throws(() => models.load('custom', root, file), /пределы/)
})
test('local control round trip', async t => {
  const root = temp(t)
  const server = control.listen(root, args => ({ ok: true, args }))
  t.after(() => server.close())
  assert.deepEqual(await control.send(root, ['params', '{"a":1}']), { ok: true, args: ['params', '{"a":1}'] })
})
test('separate downloads preserve other models and reject corrupt replacements', { skip: !process.env.WIIIII_PACKS }, t => {
  const folder = path.join(temp(t), 'models')
  for (const id of ['radium', 'puer']) {
    const item = models.library(folder).find(item => item.id === id)
    assert.equal(item.installed, false)
    const zip = fs.readFileSync(path.join(process.env.WIIIII_PACKS, path.basename(item.url)))
    models.install(id, zip, folder)
    zip[100] ^= 1
    assert.throws(() => models.install(id, zip, folder))
    assert.ok(models.load(id, folder).textures[0].length > 1000000)
  }
  assert.ok(models.library(folder).every(x => x.installed))
})

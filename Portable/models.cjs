const fs = require('node:fs')
const path = require('node:path')
const { createHash, randomUUID } = require('node:crypto')
const { unzipSync } = require('fflate')
const catalog = require('./assets/Models.json')

const index = [
  { id: 'arch', name: 'Arch-chan', file: 'Arch/arch chan model0.model3.json' },
  { id: 'radium', name: 'Radium Holly', file: 'Radium/atomholly.model3.json' },
  { id: 'puer', name: 'Puer in catenis', file: 'Puer/Puerincatenis.model3.json' }
]
const assets = path.join(__dirname, 'assets')
function manifest(id, folder) {
  const item = index.find(item => item.id === id)
  if (!item) throw Error('Неизвестный персонаж')
  return path.join(id === 'arch' ? assets : folder, item.file)
}
function asset(root, name, limit) {
  if (typeof name !== 'string' || !name || path.isAbsolute(name) || name.includes(':'))
    throw Error('Недопустимый путь к ресурсу')
  const target = fs.realpathSync(path.resolve(root, name))
  const relative = path.relative(root, target)
  if (path.isAbsolute(relative) || relative === '..' || relative.startsWith('..' + path.sep))
    throw Error('Ссылка выходит за пределы папки модели')
  const info = fs.statSync(target)
  if (!info.isFile() || info.size === 0 || info.size > limit) throw Error('Недопустимый размер файла ' + name)
  return target
}

const MB = 1024 * 1024
function parse(file) {
  if (!file || !file.toLowerCase().endsWith('.model3.json')) throw Error('Выберите .model3.json')
  const root = fs.realpathSync(path.dirname(file))
  const json = name => JSON.parse(fs.readFileSync(asset(root, name, 8 * MB), 'utf8'))
  const { Version, FileReferences: files } = json(path.basename(file))
  if (Version !== 3 || !files || !Array.isArray(files.Textures) || !files.Textures.length || files.Textures.length > 32)
    throw Error('Неверный формат экспорта Live2D')
  return { root, files, json }
}
function library(folder) {
  return index.map(({ id, name, file }) => {
    const preview = 'data:image/png;base64,' + fs.readFileSync(path.join(assets, path.dirname(file), 'Preview.png'), 'base64')
    try {
      const { root, files } = parse(manifest(id, folder))
      for (const name of [files.Moc, ...files.Textures, files.Physics].filter(Boolean)) asset(root, name, 128 * MB)
      return { id, name, preview, ...catalog[id], installed: true }
    } catch { return { id, name, preview, ...catalog[id], installed: false } }
  })
}
function load(id, folder, custom) {
  const file = id === 'custom' ? custom : manifest(id, folder)
  const { root, files, json } = parse(file)
  let budget = 384 * MB
  const read = name => {
    const bytes = fs.readFileSync(asset(root, name, Math.min(128 * MB, budget)))
    budget -= bytes.length
    return bytes
  }
  const clips = Object.create(null), expressions = Object.create(null), warnings = []
  function optional(name) {
    try { return json(name) } catch { warnings.push(String(name)); return null }
  }
  for (const [group, list] of Object.entries(files.Motions || {})) {
    list.forEach(({ File }, i) => { clips[group ? group + ' ' + (i + 1) : File] = optional(File) })
  }
  for (const { Name, File } of files.Expressions || []) expressions[Name || File] = optional(File)
  return {
    id, key: id === 'custom' ? file : id,
    name: index.find(item => item.id === id)?.name || path.basename(file).slice(0, -12),
    moc: read(files.Moc), textures: files.Textures.map(read), clips, expressions, warnings,
    physics: files.Physics ? optional(files.Physics) : null
  }
}

function downloadable(id) {
  if (!['radium', 'puer'].includes(id)) throw Error('Нет модели для скачивания')
  return catalog[id]
}
function install(id, bytes, folder) {
  const pack = downloadable(id)
  if (bytes.length !== pack.bytes || createHash('sha256').update(bytes).digest('hex') !== pack.sha256)
    throw Error('Архив повреждён. Повторите загрузку.')
  fs.mkdirSync(folder, { recursive: true })
  const stage = fs.mkdtempSync(path.join(folder, 'install-'))
  try {
    for (const [name, content] of Object.entries(unzipSync(bytes))) {
      if (name.endsWith('/')) continue
      const file = path.resolve(stage, name)
      if (!file.startsWith(stage + path.sep)) throw Error('Неверный путь в архиве')
      fs.mkdirSync(path.dirname(file), { recursive: true })
      fs.writeFileSync(file, content)
    }
    if (!library(stage).find(item => item.id === id)?.installed) throw Error('Неполная модель')
    const target = path.dirname(manifest(id, folder))
    const backup = target + '-' + randomUUID()
    if (fs.existsSync(target)) fs.renameSync(target, backup)
    try { fs.renameSync(path.dirname(manifest(id, stage)), target) }
    catch (error) {
      if (fs.existsSync(backup)) fs.renameSync(backup, target)
      throw error
    }
  } finally { fs.rmSync(stage, { recursive: true, force: true }) }
}
async function download(id, folder, notify) {
  const pack = downloadable(id)
  const response = await fetch(pack.url, { signal: AbortSignal.timeout(180000) })
  if (!response.ok) throw Error('GitHub не ответил. Повторите попытку позже.')
  const bytes = Buffer.alloc(pack.bytes)
  let offset = 0, last = -1
  for await (const chunk of response.body) {
    if (offset + chunk.length > pack.bytes) throw Error('Неверный размер архива')
    bytes.set(chunk, offset)
    offset += chunk.length
    const percent = Math.floor(offset * 99 / pack.bytes)
    if (percent !== last) notify(last = percent)
  }
  install(id, bytes.subarray(0, offset), folder)
  notify(100)
}
module.exports = { library, load, install, download }

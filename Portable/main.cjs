const { app, BrowserWindow, dialog, ipcMain, screen, session, shell } = require('electron')
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { randomUUID } = require('node:crypto')
const models = require('./models.cjs')
const control = require('./control.cjs')

const smoke = process.argv.includes('--smoke-test')
if (smoke) {
  app.setPath('userData', fs.mkdtempSync(path.join(os.tmpdir(), 'wiiiii-test-')))
  if (process.platform !== 'darwin') app.commandLine.appendSwitch('use-angle', 'swiftshader')
}
const root = app.getPath('userData')
const folder = path.join(root, 'Models', 'v1')
const saved = path.join(root, 'model.json')
let selected = 'arch', custom, candidate
try {
  const previous = JSON.parse(fs.readFileSync(saved, 'utf8'))
  selected = previous.id
  custom = previous.path
} catch {}
let main, overlay, server, overlayLoaded = false
const downloads = new Map()
const replies = new Map()
const guide = 'https://docs.live2d.com/en/cubism-editor-manual/export-moc3-motion3-files/'
const webPreferences = {
  sandbox: true, contextIsolation: true, nodeIntegration: false,
  backgroundThrottling: false, preload: path.join(__dirname, 'preload.cjs')
}
function createWindow(options) {
  const window = new BrowserWindow({ ...options, webPreferences, autoHideMenuBar: true })
  window.removeMenu()
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  window.webContents.on('will-navigate', event => event.preventDefault())
  if (smoke) window.webContents.on('console-message', event => console.log(event.message))
  return window
}
function updateOverlay({ visible, height, aspect, clickThrough }) {
  if (!visible) { overlay?.destroy(); return }
  const area = overlay ? screen.getDisplayMatching(overlay.getBounds()).workArea : screen.getPrimaryDisplay().workArea
  const h = Math.round(Math.min(area.height, Math.max(180, Math.min(840, Number(height) || 440))))
  const w = Math.min(area.width, Math.round(h * Math.max(0.2, Math.min(1.6, Number(aspect) + 0.14 || 0.6))))
  const old = overlay?.getBounds()
  const bounds = {
    x: Math.max(area.x, Math.min(old?.x ?? Infinity, area.x + area.width - w)),
    y: Math.max(area.y, Math.min(old?.y ?? Infinity, area.y + area.height - h)), width: w, height: h
  }
  if (!overlay) {
    overlayLoaded = false
    const win = overlay = createWindow({
      ...bounds, show: false, frame: false, transparent: true, alwaysOnTop: true,
      skipTaskbar: true, hasShadow: false, resizable: false, focusable: false
    })
    win.on('closed', () => { if (overlay === win) overlay = null })
    win.loadFile('overlay.html').then(() => {
      if (overlay === win) win.webContents.send('model', models.load(selected, folder, custom))
    }).catch(error => console.error(error.message))
  } else overlay.setBounds(bounds)
  overlay.setIgnoreMouseEvents(Boolean(clickThrough))
}
function dispatch(args) {
  return new Promise((resolve, reject) => {
    const id = randomUUID()
    const timer = setTimeout(() => { replies.delete(id); reject(Error('Нет ответа от WIIIII')) }, 10000)
    replies.set(id, result => { clearTimeout(timer); replies.delete(id); resolve(result) })
    main.webContents.send('command', id, args)
  })
}
function handle(channel, fn) {
  ipcMain.handle(channel, (event, ...args) => {
    if (event.sender !== main.webContents) throw Error('Недоступная команда')
    return fn(...args)
  })
}
function start() {
  main = createWindow({ title: 'WIIIII', width: 960, height: 790, minWidth: 810, minHeight: 650,
    icon: path.join(__dirname, 'icon.png'), backgroundColor: '#ffffff', show: !smoke })
  const media = (contents, permission) => contents === main.webContents && permission === 'media'
  session.defaultSession.setPermissionCheckHandler(media)
  session.defaultSession.setPermissionRequestHandler((contents, permission, callback, details) => {
    callback(media(contents, permission) && details.mediaTypes?.every(type => type === 'video'))
  })
  handle('library', () => models.library(folder))
  handle('load', id => {
    candidate = undefined
    return models.load(id === 'last' ? selected : id, folder, custom)
  })
  handle('choose', async () => {
    const { canceled, filePaths } = await dialog.showOpenDialog(main, {
      title: 'Выберите .model3.json', properties: ['openFile'], filters: [{ name: 'Live2D', extensions: ['json'] }]
    })
    if (canceled) return null
    const data = models.load('custom', folder, filePaths[0])
    candidate = filePaths[0]
    return data
  })
  handle('selected', id => {
    if (id === 'custom' && candidate) custom = candidate
    candidate = undefined
    selected = id
    fs.writeFileSync(saved, JSON.stringify({ id, path: id === 'custom' ? custom : undefined }))
    if (overlay && !overlay.webContents.isLoading()) overlay.webContents.send('model', models.load(id, folder, custom))
  })
  handle('external', url => { if (url === guide) return shell.openExternal(url) })
  handle('download', id => {
    if (!downloads.has(id)) {
      const notify = percent => main.webContents.send('progress', { id, percent })
      downloads.set(id, models.download(id, folder, notify).finally(() => downloads.delete(id)))
    }
    return downloads.get(id)
  })
  ipcMain.on('overlay', (event, options) => { if (event.sender === main.webContents) updateOverlay(options) })
  ipcMain.on('frame', (event, pose) => {
    if (event.sender === main.webContents && overlay && overlayLoaded) overlay.webContents.send('frame', pose)
  })
  ipcMain.on('reply', (event, id, result) => {
    if (event.sender === main.webContents) replies.get(id)?.(result)
  })
  ipcMain.on('ready', event => {
    if (event.sender === overlay?.webContents) {
      overlayLoaded = true
      overlay.showInactive()
    } else if (event.sender === main.webContents && !server) {
      server = control.listen(root, dispatch)
      if (smoke) require('./smoke.cjs')(main, () => overlayLoaded, root).then(() => app.exit(0), fail)
    }
  })
  const pointer = setInterval(() => {
    const win = overlay || main
    const { x, y, width, height } = win.getContentBounds()
    const cursor = screen.getCursorScreenPoint()
    const unit = n => Math.min(1, Math.max(-1, n / (height * 0.45)))
    main.webContents.send('pointer', { x: unit(cursor.x - x - (width - (overlay ? 0 : 350)) / 2),
      y: unit(y + height / 2 - cursor.y) })
  }, 33)
  main.on('closed', () => { clearInterval(pointer); server?.close(); overlay?.destroy(); app.quit() })
  main.loadFile('index.html', smoke ? { query: { test: '1' } } : {}).catch(fail)
  if (smoke) setTimeout(() => fail(Error('Smoke test timeout')), 60000)
}
function fail(error) { console.error(error); app.exit(1) }
const command = process.argv.indexOf('--control')
if (command !== -1) {
  control.send(root, process.argv.slice(command + 1)).then(result => {
    process.stdout.write(JSON.stringify(result) + '\n', () => app.exit(result.ok ? 0 : 1))
  }, () => fail(Error('Сначала запустите WIIIII')))
} else if (!app.requestSingleInstanceLock()) app.quit()
else {
  app.on('second-instance', () => { main?.restore(); main?.focus() })
  app.whenReady().then(start, fail)
}

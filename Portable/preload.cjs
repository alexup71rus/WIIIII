const { contextBridge, ipcRenderer } = require('electron')

const listen = channel => callback => ipcRenderer.on(channel, (_, data) => callback(data))
contextBridge.exposeInMainWorld('studio', {
  library: () => ipcRenderer.invoke('library'),
  load: id => ipcRenderer.invoke('load', id),
  selected: id => ipcRenderer.invoke('selected', id),
  choose: () => ipcRenderer.invoke('choose'),
  external: url => ipcRenderer.invoke('external', url),
  download: id => ipcRenderer.invoke('download', id),
  onProgress: listen('progress'),
  onPointer: listen('pointer'),
  overlay: options => ipcRenderer.send('overlay', options),
  frame: values => ipcRenderer.send('frame', values),
  onFrame: listen('frame'),
  onModel: listen('model'),
  ready: () => ipcRenderer.send('ready'),
  onCommand: callback => ipcRenderer.on('command', async (_, id, args) => {
    try { ipcRenderer.send('reply', id, await callback(args)) }
    catch (error) { ipcRenderer.send('reply', id, { ok: false, error: error.message }) }
  })
})

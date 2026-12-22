const {contextBridge, ipcRenderer} = require('electron')

contextBridge.exposeInMainWorld('omega', {
  catalog: () => ipcRenderer.invoke('catalog'),
  normalize: text => ipcRenderer.invoke('normalize', text),
  dial: (id, text) => ipcRenderer.send('dial', id, text),
  hangup: id => ipcRenderer.send('hangup', id),
  send: (id, bytes) => ipcRenderer.send('write', id, bytes),
  consumed: (id, size) => ipcRenderer.send('consumed', id, size),
  save: (name, data) => ipcRenderer.invoke('save', name, data),
  fullscreen: () => ipcRenderer.send('fullscreen'),
  listen: callback => ipcRenderer.on('terminal', (_, id, type, value) => callback(id, type, value))
})

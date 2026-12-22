'use strict'
const {app, BrowserWindow, ipcMain, dialog, Menu} = require('electron')
const path = require('node:path')
const {pathToFileURL} = require('node:url')
const fs = require('node:fs')
const {Link, address} = require('./network.cjs')
const page = path.join(__dirname, 'ui', 'index.html')
const catalog = fs.readFileSync(path.join(__dirname, fs.existsSync(path.join(__dirname, 'boards.csv'))
  ? 'boards.csv' : '../directory/boards.csv'), 'utf8')

app.setName('OmegaTerm')
let win, saving = false
const link = new Link((id, type, value) => {
  if (win && !win.isDestroyed()) win.webContents.send('terminal', id, type, value)
})
function trusted(event) {
  return win && event.sender === win.webContents && event.senderFrame &&
    event.senderFrame === win.webContents.mainFrame && event.senderFrame.url === pathToFileURL(page).href
}

ipcMain.handle('catalog', event => trusted(event) ? catalog : '')
ipcMain.handle('normalize', (event, text) => trusted(event) && address(text)?.label)
ipcMain.on('dial', (event, id, text) => {
  if (trusted(event) && Number.isSafeInteger(id)) link.open(id, text)
})
ipcMain.on('hangup', (event, id) => { if (trusted(event) && link.id === id) link.close() })
ipcMain.on('write', (event, id, bytes) => { if (trusted(event)) link.write(id, bytes) })
ipcMain.on('consumed', (event, id, size) => { if (trusted(event)) link.consumed(id, size) })
ipcMain.on('fullscreen', event => { if (trusted(event)) win.setFullScreen(!win.isFullScreen()) })
ipcMain.handle('save', async (event, suggested, data) => {
  if (!trusted(event) || saving || typeof suggested !== 'string' ||
      !(data instanceof Uint8Array) || data.length > 16777216) return 'Failed to save'
  saving = true
  try {
    const ext = /\.seq$/i.test(suggested) ? '.seq' : '.prg'
    let base = suggested.replace(/\.(prg|seq)$/i, '').replace(/[^a-zA-Z0-9 _-]/g, '_').slice(0, 48).trim()
    if (!base || /^(con|prn|aux|nul|com\d|lpt\d)$/i.test(base)) base = 'OmegaTerm'
    const result = await dialog.showSaveDialog(win, {
      title: 'Save C64 file', defaultPath: path.join(app.getPath('downloads'), base + ext),
      filters: [{name:'Commodore 64', extensions:[ext.slice(1)]}]
    })
    if (result.canceled || !result.filePath) return 'Save canceled'
    await fs.promises.writeFile(result.filePath, data)
    return 'File saved'
  } catch { return 'Could not save file' }
  finally { saving = false }
})

function createWindow() {
  win = new BrowserWindow({
    title: 'OmegaTerm', icon: path.join(__dirname, 'ui', 'icon.png'),
    width: 1000, height: 760, useContentSize: true, minWidth: 680, minHeight: 540,
    show: false, backgroundColor: '#0a0c20',
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'), nodeIntegration: false,
      sandbox: true, contextIsolation: true, webSecurity: true,
      backgroundThrottling: false, spellcheck: false, devTools: !app.isPackaged
    }
  })
  const web = win.webContents
  web.session.setPermissionRequestHandler((_w, _p, done) => done(false))
  web.session.setPermissionCheckHandler(() => false)
  web.session.on('will-download', e => e.preventDefault())
  web.setWindowOpenHandler(() => ({action:'deny'}))
  web.on('will-navigate', e => e.preventDefault())
  web.on('render-process-gone', () => link.close())
  web.on('did-start-loading', () => link.close())
  win.on('closed', () => { link.close(); win = null })
  win.once('ready-to-show', () => win?.show())
  win.loadFile(page)
}
app.whenReady().then(() => {
  Menu.setApplicationMenu(process.platform === 'darwin' ? Menu.buildFromTemplate([
    {role:'appMenu'}, {role:'editMenu'}, {role:'windowMenu'}
  ]) : null)
  createWindow()
  app.on('activate', () => { if (!win) createWindow() })
})
app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit() })

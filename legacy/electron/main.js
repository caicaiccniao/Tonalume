// Tonalume v3 前端主进程
// 职责：创建毛玻璃窗口、托盘、媒体键桥接、启动 Python 后端服务、文件对话框。
const { app, BrowserWindow, ipcMain, dialog, Tray, Menu, nativeImage, screen } = require('electron');
const { spawn } = require('child_process');
const path = require('path');
const readline = require('readline');

// ---------- Python 后端 ----------
const PYTHON = process.env.MUSICPLAYER_PYTHON || 'C:\\Users\\ASUS\\miniconda3\\python.exe';
const SERVICE = path.join(__dirname, '..', 'service.py');

let svc = null;
let pending = new Map();     // id -> resolve
let nextId = 1;
let mainWindow = null;
let tray = null;
let quitting = false;

function startService() {
  svc = spawn(PYTHON, [SERVICE], { stdio: ['pipe', 'pipe', 'pipe'] });

  const rl = readline.createInterface({ input: svc.stdout });
  rl.on('line', (line) => {
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.event !== undefined) {
      // 事件 → 转发到渲染进程
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send('svc:event', { event: msg.event, data: msg.data });
      }
    } else if (msg.id !== undefined) {
      const resolver = pending.get(msg.id);
      if (resolver) {
        pending.delete(msg.id);
        if (msg.error !== undefined) resolver({ error: msg.error });
        else resolver({ result: msg.result });
      }
    }
  });

  svc.stderr.on('data', (d) => {
    if (process.env.MUSICPLAYER_DEBUG) console.error('[backend]', d.toString());
  });

  svc.on('exit', (code) => {
    if (!quitting && process.env.MUSICPLAYER_DEBUG) {
      console.error('[backend] 退出，code=', code);
    }
  });
}

function call(method, params) {
  return new Promise((resolve) => {
    const id = nextId++;
    pending.set(id, resolve);
    svc.stdin.write(JSON.stringify({ id, method, params: params || {} }) + '\n');
    // 超时保护
    setTimeout(() => {
      if (pending.has(id)) {
        pending.delete(id);
        resolve({ error: 'timeout' });
      }
    }, 30000);
  });
}

// ---------- 窗口 ----------
function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1180,
    height: 740,
    minWidth: 880,
    minHeight: 560,
    frame: false,
    transparent: true,
    backgroundColor: '#00000000',
    backgroundMaterial: 'mica',   // Windows 11 原生云母
    titleBarStyle: 'hidden',
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false,
    },
  });

  mainWindow.loadFile(path.join(__dirname, '..', 'ui', 'index.html'));

  mainWindow.on('maximize', () => mainWindow.webContents.send('win:maximized', true));
  mainWindow.on('unmaximize', () => mainWindow.webContents.send('win:maximized', false));

  // 关闭 → 最小化到托盘（除非真正退出）
  mainWindow.on('close', (e) => {
    if (!quitting) {
      e.preventDefault();
      mainWindow.hide();
    }
  });
}

// ---------- 托盘 ----------
function createTray() {
  const icon = nativeImage.createFromPath(path.join(__dirname, '..', 'ui', 'icon.png'));
  tray = new Tray(icon);
  const menu = Menu.buildFromTemplate([
    { label: '显示 / 隐藏', click: () => { if (mainWindow.isVisible()) mainWindow.hide(); else mainWindow.show(); } },
    { label: '播放 / 暂停', click: () => call('toggle_pause') },
    { label: '上一首', click: () => call('previous') },
    { label: '下一首', click: () => call('next') },
    { type: 'separator' },
    { label: '退出', click: () => { quitting = true; app.quit(); } },
  ]);
  tray.setToolTip('Tonalume · 玻璃音匣');
  tray.setContextMenu(menu);
  tray.on('double-click', () => { if (mainWindow.isVisible()) mainWindow.hide(); else mainWindow.show(); });
}

// ---------- IPC ----------
ipcMain.handle('svc:call', async (_e, method, params) => {
  return await call(method, params);
});

ipcMain.handle('win:minimize', () => mainWindow.minimize());
ipcMain.handle('win:toggleMaximize', () => {
  if (mainWindow.isMaximized()) mainWindow.unmaximize(); else mainWindow.maximize();
});
ipcMain.handle('win:close', () => { mainWindow.hide(); });
ipcMain.handle('win:isMaximized', () => mainWindow.isMaximized());

ipcMain.handle('dialog:pickFolder', async () => {
  const r = await dialog.showOpenDialog(mainWindow, { properties: ['openDirectory'] });
  return r.canceled ? null : r.filePaths[0];
});

ipcMain.handle('dialog:pickFiles', async () => {
  const r = await dialog.showOpenDialog(mainWindow, {
    properties: ['openFile', 'multiSelections'],
    filters: [{ name: '音频', extensions: ['mp3', 'flac', 'wav', 'ogg', 'opus', 'aac', 'm4a', 'alac', 'ape', 'dsf', 'dff'] }],
  });
  return r.canceled ? [] : r.filePaths;
});

ipcMain.handle('dialog:saveM3u', async () => {
  const r = await dialog.showSaveDialog(mainWindow, {
    filters: [{ name: '播放列表', extensions: ['m3u'] }],
    defaultPath: 'playlist.m3u',
  });
  return r.canceled ? null : r.filePath;
});

ipcMain.handle('dialog:openM3u', async () => {
  const r = await dialog.showOpenDialog(mainWindow, {
    properties: ['openFile'],
    filters: [{ name: '播放列表', extensions: ['m3u'] }],
  });
  return r.canceled ? null : r.filePaths[0];
});

// ---------- 桌面歌词 ----------
let lyricsWin = null;
function createLyricsWin() {
  if (lyricsWin && !lyricsWin.isDestroyed()) { lyricsWin.show(); return; }
  const { width, height } = screen.getPrimaryDisplay().workAreaSize;
  lyricsWin = new BrowserWindow({
    width: 900, height: 130,
    x: Math.round((width - 900) / 2),
    y: height - 210,
    frame: false, transparent: true, alwaysOnTop: true,
    skipTaskbar: true, focusable: false, resizable: false, hasShadow: false,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: false },
  });
  lyricsWin.setAlwaysOnTop(true, 'screen-saver');
  lyricsWin.loadFile(path.join(__dirname, '..', 'ui', 'lyrics.html'));
}

ipcMain.handle('lyrics:toggle', (_e, on) => {
  if (on) createLyricsWin();
  else { if (lyricsWin && !lyricsWin.isDestroyed()) lyricsWin.close(); lyricsWin = null; }
});

ipcMain.on('lyrics:update', (_e, data) => {
  if (lyricsWin && !lyricsWin.isDestroyed()) lyricsWin.webContents.send('lyrics:line', data);
});

app.whenReady().then(() => {
  startService();
  createWindow();
  createTray();
});

app.on('window-all-closed', () => { /* 常驻托盘，不退出 */ });
app.on('before-quit', () => { quitting = true; if (svc) { try { svc.stdin.write('{"id":999999,"method":"shutdown"}\n'); } catch {} svc.kill(); } });

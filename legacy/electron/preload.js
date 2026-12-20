// 预加载脚本：暴露安全 API 给渲染进程
const { contextBridge, ipcRenderer, webUtils } = require('electron');

contextBridge.exposeInMainWorld('api', {
  // 调用后端
  call: (method, params) => ipcRenderer.invoke('svc:call', method, params),
  // 订阅后端事件
  onEvent: (cb) => ipcRenderer.on('svc:event', (_e, payload) => cb(payload.event, payload.data)),
  // 窗口控制
  minimize: () => ipcRenderer.invoke('win:minimize'),
  toggleMaximize: () => ipcRenderer.invoke('win:toggleMaximize'),
  close: () => ipcRenderer.invoke('win:close'),
  isMaximized: () => ipcRenderer.invoke('win:isMaximized'),
  onMaximized: (cb) => ipcRenderer.on('win:maximized', (_e, v) => cb(v)),
  // 文件对话框
  pickFolder: () => ipcRenderer.invoke('dialog:pickFolder'),
  pickFiles: () => ipcRenderer.invoke('dialog:pickFiles'),
  saveM3u: () => ipcRenderer.invoke('dialog:saveM3u'),
  openM3u: () => ipcRenderer.invoke('dialog:openM3u'),
  // 拖拽文件路径
  getPathForFile: (file) => webUtils.getPathForFile(file),
  // 桌面歌词
  toggleDesktopLyrics: (on) => ipcRenderer.invoke('lyrics:toggle', on),
  sendLyrics: (line, next) => ipcRenderer.send('lyrics:update', { line, next }),
  onLyricsLine: (cb) => ipcRenderer.on('lyrics:line', (_e, data) => cb(data)),
});

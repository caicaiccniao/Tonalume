// Tonalume v3 前端逻辑
"use strict";

// ---------- 后端调用封装 ----------
async function call(method, params) {
  const r = await window.api.call(method, params || {});
  if (r && r.error) throw new Error(r.error);
  return r ? r.result : undefined;
}

// ---------- 状态 ----------
const state = {
  playlist: [],
  index: -1,
  status: null,
  mode: "sequence",
  currentLyrics: null,   // {lines:[[t,text],...]}
  view: "songs",
  search: "",
  sort: "order",
  albumColor: null,
  desktopLyrics: false,
  eq: null,
};

const MODE_ICONS = { sequence: "🔁", repeat_all: "🔁", repeat_one: "🔂", shuffle: "🔀" };
const MODE_NAMES = { sequence: "顺序", repeat_all: "列表循环", repeat_one: "单曲循环", shuffle: "随机" };
const EQ_FREQ_LABELS = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"];
const EQ_PRESETS = {
  flat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  rock: [5, 3, -1, -2, 2, 3, 3, 2, 2, 3],
  pop: [-1, 1, 3, 4, 3, 0, -1, -1, 0, 0],
  bass: [6, 5, 3, 1, 0, 0, -1, -2, -3, -4],
};

// ---------- DOM ----------
const $ = (id) => document.getElementById(id);
const els = {
  cover: $("cover"), trackTitle: $("trackTitle"), trackArtist: $("trackArtist"),
  trackAlbum: $("trackAlbum"), formatBadge: $("formatBadge"), rateBadge: $("rateBadge"),
  spectrum: $("spectrum"), trackList: $("trackList"), albumGrid: $("albumGrid"),
  artistGrid: $("artistGrid"), lyricsPanel: $("lyricsPanel"), lyricsLines: $("lyricsLines"),
  searchBox: $("searchBox"), sortSelect: $("sortSelect"),
  btnPlay: $("btnPlay"), btnPrev: $("btnPrev"), btnNext: $("btnNext"),
  btnMode: $("btnMode"), btnMute: $("btnMute"),
  progress: $("progress"), timeCurrent: $("timeCurrent"), timeTotal: $("timeTotal"),
  volume: $("volume"), qualitySelect: $("qualitySelect"), deviceSelect: $("deviceSelect"),
  btnLyrics: $("btnLyrics"), btnDesktopLyrics: $("btnDesktopLyrics"),
  settingsOverlay: $("settingsOverlay"), replaygainToggle: $("replaygainToggle"),
  exclusiveToggle: $("exclusiveToggle"), glassIntensity: $("glassIntensity"),
  darkToggle: $("darkToggle"), eqSliders: $("eqSliders"), deviceLine: $("deviceLine"),
};

// ---------- 工具 ----------
function fmtTime(s) {
  s = Math.max(0, Math.floor(s || 0));
  const m = Math.floor(s / 60), ss = s % 60;
  return m + ":" + String(ss).padStart(2, "0");
}
function debounce(fn, ms) { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); }; }

// ---------- 初始化 ----------
async function init() {
  wireWindowControls();
  wireEvents();
  wireUI();
  buildEqSliders();
  await refreshAll();
  startPolls();
}

async function refreshAll() {
  try { state.status = await call("get_status"); } catch {}
  await loadPlaylist();
  await loadDevices();
  applyStatus(state.status);
}

async function loadPlaylist() {
  try { state.playlist = await call("get_playlist") || []; } catch { state.playlist = []; }
  renderList();
}

async function loadDevices() {
  try {
    const devs = await call("list_devices");
    els.deviceSelect.innerHTML = "";
    for (const d of devs) {
      const o = document.createElement("option");
      o.value = String(d.id);
      o.textContent = d.name.slice(0, 40);
      els.deviceSelect.appendChild(o);
    }
    if (state.status && state.status.device != null) els.deviceSelect.value = String(state.status.device);
  } catch {}
}

// ---------- 窗口控制 ----------
function wireWindowControls() {
  $("btnMin").onclick = () => window.api.minimize();
  $("btnMax").onclick = () => window.api.toggleMaximize();
  $("btnClose").onclick = () => window.api.close();
  window.api.onMaximized((v) => { $("btnMax").innerHTML = v ? "❐" : "&#x25A1;"; });
  window.api.isMaximized().then((v) => { $("btnMax").innerHTML = v ? "❐" : "&#x25A1;"; });
}

// ---------- 后端事件 ----------
function wireEvents() {
  window.api.onEvent((event, data) => {
    if (event === "track_start") onTrackStart(data);
    else if (event === "state") { state.status = state.status || {}; state.status.state = data.state; applyStatus(state.status); }
  });
}

function onTrackStart(data) {
  state.index = data.index;
  state.currentLyrics = null;
  els.lyricsLines.innerHTML = "";
  updateCover();
  loadLyrics();
  updateMediaSession();
  applyStatus({ index: data.index, track: data.title, artist: data.artist, album: data.album, format: data.format, sample_rate: data.sample_rate, duration: data.duration });
  renderList();
}

// ---------- 状态应用 ----------
function applyStatus(st) {
  if (!st) return;
  state.status = st;
  state.index = st.index;
  state.mode = st.mode;
  els.trackTitle.textContent = st.track || "未在播放";
  els.trackArtist.textContent = st.artist ? st.artist + (st.album ? " · " + st.album : "") : "—";
  els.trackAlbum.textContent = "";
  els.formatBadge.textContent = (st.format || "").toUpperCase();
  els.formatBadge.classList.toggle("hidden", !st.format);
  els.rateBadge.textContent = (st.sample_rate || "") + " Hz";
  els.rateBadge.classList.toggle("hidden", !st.sample_rate);
  // 播放按钮
  els.btnPlay.textContent = st.state === "playing" ? "⏸" : "▶";
  // 模式
  els.btnMode.textContent = MODE_ICONS[st.mode] || "🔁";
  els.btnMode.title = "模式：" + (MODE_NAMES[st.mode] || st.mode);
  // 音量/静音
  if (!document.activeElement || document.activeElement !== els.volume) {
    els.volume.value = Math.round(st.volume * 100);
  }
  els.btnMute.textContent = st.muted ? "🔇" : "🔊";
  // 进度
  const dur = st.duration || 0;
  els.timeTotal.textContent = fmtTime(dur);
  els.timeCurrent.textContent = fmtTime(st.position);
  els.progress.value = dur > 0 ? Math.round((st.position / dur) * 1000) : 0;
  // 音质/独占/ReplayGain
  els.qualitySelect.value = st.quality || "auto";
  els.exclusiveToggle.checked = !!st.exclusive;
  els.replaygainToggle.checked = !!st.replaygain;
  updateMediaSession();
}

// ---------- 列表渲染 ----------
function renderList() {
  const list = els.trackList, albumG = els.albumGrid, artistG = els.artistGrid, lp = els.lyricsPanel;
  const showLyrics = lp && !lp.classList.contains("hidden");
  list.classList.toggle("hidden", showLyrics);
  albumG.classList.add("hidden");
  artistG.classList.add("hidden");

  if (state.view === "songs" && !showLyrics) {
    list.classList.remove("hidden");
    renderSongList();
  } else if (state.view === "albums") {
    albumG.classList.remove("hidden");
    renderGrouped("album");
  } else if (state.view === "artists") {
    artistG.classList.remove("hidden");
    renderGrouped("artist");
  }
}

function filtered() {
  const q = state.search.trim().toLowerCase();
  let arr = state.playlist.map((t, i) => ({ ...t, _i: i }));
  if (q) arr = arr.filter(t => (t.title || "").toLowerCase().includes(q) || (t.artist || "").toLowerCase().includes(q) || (t.album || "").toLowerCase().includes(q));
  const s = state.sort;
  if (s === "title") arr.sort((a, b) => (a.title || "").localeCompare(b.title || ""));
  else if (s === "artist") arr.sort((a, b) => (a.artist || "").localeCompare(b.artist || ""));
  else if (s === "album") arr.sort((a, b) => (a.album || "").localeCompare(b.album || ""));
  else if (s === "duration") arr.sort((a, b) => (a.duration || 0) - (b.duration || 0));
  return arr;
}

function renderSongList() {
  const arr = filtered();
  if (!arr.length) { els.trackList.innerHTML = `<div class="empty">${state.playlist.length ? "无匹配结果" : "还没有歌曲，点左侧“添加文件夹”或把音乐文件拖进来"}</div>`; return; }
  els.trackList.innerHTML = arr.map(t => `
    <li class="track-item ${t._i === state.index ? "playing" : ""}" data-index="${t._i}">
      <span class="idx">${t._i === state.index ? "♪" : t._i + 1}</span>
      <div class="t-info">
        <div class="t-title">${escapeHtml(t.title)}</div>
        <div class="t-sub">${escapeHtml(t.artist || "未知艺术家")} · ${escapeHtml(t.album || "未知专辑")}</div>
      </div>
      <span class="t-dur">${fmtTime(t.duration)}</span>
    </li>`).join("");
}

function renderGrouped(field) {
  const arr = filtered();
  const groups = new Map();
  for (const t of arr) {
    const key = (t[field] || "未知").trim() || "未知";
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(t);
  }
  const target = field === "album" ? els.albumGrid : els.artistGrid;
  const items = [...groups.entries()].map(([name, tracks], gi) => `
    <div class="card" data-g="${gi}" data-field="${field}" data-name="${escapeHtml(name)}">
      <img data-cover="${field === 'album' ? tracks[0]._i : ''}" alt="" />
      <div class="c-name">${escapeHtml(name)}</div>
      <div class="c-sub">${tracks.length} 首</div>
    </div>`).join("");
  target.innerHTML = items;
  // 懒加载专辑封面
  if (field === "album") {
    [...groups.values()].forEach(async (tracks, gi) => {
      if (!tracks.length) return;
      const data = await safeCover(tracks[0]._i);
      if (data) {
        const img = target.querySelector(`.card[data-g="${gi}"] img`);
        if (img) img.src = data;
      }
    });
  } else {
    target.querySelectorAll(".card img").forEach(img => img.remove());
  }
}

async function safeCover(index) {
  try {
    const c = await call("get_cover", { index });
    if (c && c.data) return "data:" + c.mime + ";base64," + c.data;
  } catch {}
  return null;
}

function escapeHtml(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}

// ---------- 封面 / 取色 ----------
async function updateCover() {
  const data = await safeCover(state.index);
  if (data) {
    els.cover.src = data;
    extractColor(data);
  } else {
    els.cover.src = "icon.png";
    resetColor();
  }
}

function extractColor(src) {
  const img = new Image();
  img.onload = () => {
    try {
      const c = document.createElement("canvas");
      c.width = c.height = 8;
      const ctx = c.getContext("2d");
      ctx.drawImage(img, 0, 0, 8, 8);
      const d = ctx.getImageData(0, 0, 8, 8).data;
      let r = 0, g = 0, b = 0, n = 0;
      for (let i = 0; i < d.length; i += 4) { r += d[i]; g += d[i + 1]; b += d[i + 2]; n++; }
      r = r / n | 0; g = g / n | 0; b = b / n | 0;
      state.albumColor = [r, g, b];
      applyBodyColor();
    } catch {}
  };
  img.src = src;
}

function resetColor() { state.albumColor = null; applyBodyColor(); }

function applyBodyColor() {
  const glass = (parseInt(els.glassIntensity.value) || 60) / 100;
  const base = 0.28 + glass * 0.25;
  let a = "rgba(125,92,240,0.20)", b = "rgba(86,168,255,0.15)";
  if (state.albumColor) {
    const [r, g, bl] = state.albumColor;
    a = `rgba(${r},${g},${bl},0.34)`;
    b = `rgba(${r},${g},${bl},0.16)`;
  }
  document.body.style.background =
    `radial-gradient(1200px 800px at 18% -10%, ${a}, transparent 60%),` +
    `radial-gradient(1000px 700px at 100% 110%, ${b}, transparent 60%),` +
    `rgba(10,12,18,${base.toFixed(3)})`;
}

// ---------- 歌词 ----------
async function loadLyrics() {
  if (state.index < 0) return;
  try {
    const lr = await call("get_lyrics", { index: state.index });
    state.currentLyrics = lr || null;
    renderLyrics();
  } catch {}
}

function renderLyrics() {
  if (!state.currentLyrics || !state.currentLyrics.lines.length) {
    els.lyricsLines.innerHTML = `<div class="empty">无歌词</div>`;
    return;
  }
  els.lyricsLines.innerHTML = state.currentLyrics.lines.map(([t, txt]) =>
    `<div class="lyric-line" data-t="${t}">${escapeHtml(txt)}</div>`).join("");
}

function highlightLyric(pos) {
  const lines = state.currentLyrics && state.currentLyrics.lines;
  if (!lines || !lines.length) return;
  let idx = -1;
  for (let i = 0; i < lines.length; i++) { if (lines[i][0] <= pos) idx = i; else break; }
  const all = els.lyricsLines.querySelectorAll(".lyric-line");
  all.forEach((el, i) => {
    el.classList.toggle("active", i === idx);
    if (i === idx) el.scrollIntoView({ block: "center", behavior: "smooth" });
  });
  // 桌面歌词
  if (state.desktopLyrics && idx >= 0) {
    window.api.sendLyrics && window.api.sendLyrics(lines[idx][1], lines[idx + 1] ? lines[idx + 1][1] : "");
  }
}

// ---------- 频谱 ----------
const specCtx = els.spectrum.getContext("2d");
function drawSpectrum(bands) {
  const w = els.spectrum.width, h = els.spectrum.height;
  specCtx.clearRect(0, 0, w, h);
  const n = bands.length;
  const bw = w / n;
  for (let i = 0; i < n; i++) {
    const v = bands[i];
    const bh = Math.max(2, v * h * 0.9);
    const x = i * bw, y = h - bh;
    const grad = specCtx.createLinearGradient(0, y, 0, h);
    grad.addColorStop(0, "rgba(125,92,240,0.9)");
    grad.addColorStop(1, "rgba(86,168,255,0.6)");
    specCtx.fillStyle = grad;
    specCtx.fillRect(x + 1, y, bw - 2, bh);
  }
}

// ---------- 轮询 ----------
function startPolls() {
  setInterval(async () => {
    try {
      const st = await call("get_status");
      applyStatus(st);
      if (state.currentLyrics) highlightLyric(st.position);
    } catch {}
  }, 250);

  setInterval(async () => {
    if (!(state.status && state.status.state === "playing")) { drawSpectrum([]); return; }
    try {
      const bands = await call("get_spectrum", { bands: 48 });
      drawSpectrum(bands);
    } catch {}
  }, 90);
}

// ---------- SMTC 媒体控制 ----------
function updateMediaSession() {
  if (!("mediaSession" in navigator)) return;
  const st = state.status || {};
  navigator.mediaSession.metadata = new MediaMetadata({
    title: st.track || "Tonalume",
    artist: st.artist || "",
    album: st.album || "",
    artwork: els.cover.src && els.cover.src.startsWith("data:") ? [{ src: els.cover.src, sizes: "512x512", type: "image/jpeg" }] : [],
  });
  navigator.mediaSession.playbackState = st.state === "playing" ? "playing" : (st.state === "paused" ? "paused" : "none");
}
if ("mediaSession" in navigator) {
  navigator.mediaSession.setActionHandler("play", () => call("resume"));
  navigator.mediaSession.setActionHandler("pause", () => call("pause"));
  navigator.mediaSession.setActionHandler("previoustrack", () => call("previous"));
  navigator.mediaSession.setActionHandler("nexttrack", () => call("next"));
  navigator.mediaSession.setActionHandler("seekto", (d) => call("seek", { seconds: d.seekTime }));
  navigator.mediaSession.setActionHandler("seekbackward", (d) => call("seek", { seconds: (state.status.position || 0) - (d.seekOffset || 10) }));
  navigator.mediaSession.setActionHandler("seekforward", (d) => call("seek", { seconds: (state.status.position || 0) + (d.seekOffset || 10) }));
}

// ---------- UI 事件 ----------
function wireUI() {
  // 播放控制
  els.btnPlay.onclick = () => call("toggle_pause");
  els.btnPrev.onclick = () => call("previous");
  els.btnNext.onclick = () => call("next");
  els.btnMode.onclick = async () => {
    const order = ["sequence", "repeat_all", "repeat_one", "shuffle"];
    const cur = order.indexOf(state.mode);
    const next = order[(cur + 1) % order.length];
    try { await call("set_mode", { mode: next }); state.mode = next; applyStatus(state.status); } catch (e) { alert(e.message); }
  };
  els.btnMute.onclick = () => call("toggle_mute");

  // 进度
  els.progress.addEventListener("input", (e) => { els.timeCurrent.textContent = fmtTime(e.target.value / 1000 * (state.status.duration || 0)); });
  els.progress.addEventListener("change", async (e) => {
    const sec = e.target.value / 1000 * (state.status.duration || 0);
    await call("seek", { seconds: sec });
  });

  // 音量
  els.volume.addEventListener("input", debounce(async (e) => { await call("set_volume", { v: e.target.value / 100 }); }, 120));

  // 音质/设备
  els.qualitySelect.onchange = (e) => call("set_quality", { quality: e.target.value });
  els.deviceSelect.onchange = (e) => call("set_device", { device: parseInt(e.target.value, 10) });

  // 列表点击
  els.trackList.addEventListener("click", (e) => {
    const item = e.target.closest(".track-item");
    if (item) playIndex(parseInt(item.dataset.index, 10));
  });
  els.trackList.addEventListener("dblclick", (e) => {
    const item = e.target.closest(".track-item");
    if (item) playIndex(parseInt(item.dataset.index, 10));
  });
  document.addEventListener("click", (e) => {
    const card = e.target.closest(".card[data-field='album']");
    if (card) {
      const name = card.dataset.name;
      const first = filtered().find(t => (t.album || "").trim() === name || (!t.album && "未知" === name));
      if (first) playIndex(first._i);
    }
  });

  // 搜索/排序
  els.searchBox.addEventListener("input", debounce((e) => { state.search = e.target.value; renderList(); }, 150));
  els.sortSelect.onchange = (e) => { state.sort = e.target.value; renderList(); };

  // 视图切换
  document.querySelectorAll(".nav-btn").forEach(b => b.onclick = () => {
    document.querySelectorAll(".nav-btn").forEach(x => x.classList.remove("active"));
    b.classList.add("active");
    state.view = b.dataset.view;
    if (state.view !== "songs") closeLyrics();
    renderList();
  });

  // 添加
  $("btnAddFolder").onclick = async () => {
    const d = await window.api.pickFolder();
    if (d) { const n = await call("add", { paths: [d], recursive: true }); await loadPlaylist(); }
  };
  $("btnAddFiles").onclick = async () => {
    const fs = await window.api.pickFiles();
    if (fs && fs.length) { await call("add", { paths: fs }); await loadPlaylist(); }
  };
  $("btnImportM3u").onclick = async () => {
    const f = await window.api.openM3u();
    if (f) { await call("load_playlist", { path: f }); await loadPlaylist(); }
  };
  $("btnExportM3u").onclick = async () => {
    const f = await window.api.saveM3u();
    if (f) await call("save_playlist", { path: f });
  };

  // 歌词
  els.btnLyrics.onclick = () => { toggleLyrics(); };
  els.btnDesktopLyrics.onclick = () => toggleDesktopLyrics();

  // 设置
  $("btnSettings").onclick = () => els.settingsOverlay.classList.remove("hidden");
  $("btnCloseSettings").onclick = () => els.settingsOverlay.classList.add("hidden");
  els.settingsOverlay.addEventListener("click", (e) => { if (e.target === els.settingsOverlay) els.settingsOverlay.classList.add("hidden"); });
  els.replaygainToggle.onchange = (e) => call("set_replaygain", { enabled: e.target.checked });
  els.exclusiveToggle.onchange = (e) => call("set_exclusive", { enabled: e.target.checked });
  els.glassIntensity.addEventListener("input", debounce(applyBodyColor, 120));
  els.darkToggle.onchange = (e) => document.body.classList.toggle("light", !e.target.checked);

  // 拖放
  window.addEventListener("dragover", (e) => e.preventDefault());
  window.addEventListener("drop", async (e) => {
    e.preventDefault();
    const paths = [];
    for (const f of e.dataTransfer.files) {
      try { paths.push(window.api.getPathForFile(f)); } catch {}
    }
    if (paths.length) { await call("add", { paths }); await loadPlaylist(); }
  });
}

function playIndex(i) {
  if (i >= 0) call("play", { index: i }).catch(e => console.error(e));
}

function toggleLyrics() {
  const show = els.lyricsPanel.classList.contains("hidden");
  els.lyricsPanel.classList.toggle("hidden", !show);
  els.btnLyrics.classList.toggle("on", show);
  els.trackList.classList.toggle("hidden", show);
  els.albumGrid.classList.add("hidden");
  els.artistGrid.classList.add("hidden");
  if (show && (!state.currentLyrics)) loadLyrics();
}

function closeLyrics() {
  els.lyricsPanel.classList.add("hidden");
  els.btnLyrics.classList.remove("on");
  els.trackList.classList.remove("hidden");
}

function toggleDesktopLyrics() {
  state.desktopLyrics = !state.desktopLyrics;
  els.btnDesktopLyrics.classList.toggle("on", state.desktopLyrics);
  window.api.toggleDesktopLyrics && window.api.toggleDesktopLyrics(state.desktopLyrics);
}

// ---------- EQ ----------
function buildEqSliders() {
  els.eqSliders.innerHTML = "";
  for (let i = 0; i < 10; i++) {
    const div = document.createElement("div");
    div.className = "eq-band";
    const inp = document.createElement("input");
    inp.type = "range"; inp.min = "-12"; inp.max = "12"; inp.step = "1"; inp.value = "0";
    inp.dataset.band = i;
    inp.addEventListener("input", debounce(async (e) => {
      await call("set_eq", { band: parseInt(e.target.dataset.band, 10), gain: parseFloat(e.target.value) });
    }, 100));
    const lab = document.createElement("div");
    lab.className = "eq-label"; lab.textContent = EQ_FREQ_LABELS[i];
    div.appendChild(inp); div.appendChild(lab);
    els.eqSliders.appendChild(div);
  }
  document.querySelectorAll(".eq-presets button").forEach(b => b.onclick = async () => {
    const gains = EQ_PRESETS[b.dataset.preset];
    await call("set_eq_all", { gains });
    setEqSliders(gains);
  });
}

function setEqSliders(gains) {
  const inputs = els.eqSliders.querySelectorAll("input");
  gains.forEach((g, i) => { if (inputs[i]) inputs[i].value = g; });
}

// 同步后端 EQ 到滑块
async function syncEq() {
  try { const st = await call("get_status"); if (st && st.eq) setEqSliders(st.eq); } catch {}
}

init().then(syncEq).catch(e => console.error(e));

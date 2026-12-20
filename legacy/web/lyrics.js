// 桌面歌词页面
window.api.onLyricsLine(({ line, next }) => {
  document.getElementById("line").textContent = line || "";
  document.getElementById("next").textContent = next || "";
});

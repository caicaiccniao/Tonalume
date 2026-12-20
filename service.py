# -*- coding: utf-8 -*-
"""
Tonalume 后端服务：JSON-RPC over stdin/stdout。

供 Electron / 其它前端通过子进程调用。协议：
  请求（一行 JSON）：{"id": 1, "method": "play", "params": {"index": 0}}
  响应（一行 JSON）：{"id": 1, "result": {...}} 或 {"id": 1, "error": "..."}
  事件（一行 JSON，主动推送）：{"event": "track_start", "data": {...}}

方法列表见 METHODS 字典。ffmpeg 的 stderr 已丢弃，stdout 只用于协议。
"""

import base64
import json
import sys
import threading

from player_core import Player, PlaybackError

_stdout_lock = threading.Lock()


def _emit(event, data):
    with _stdout_lock:
        sys.stdout.write(json.dumps({"event": event, "data": data}, ensure_ascii=False) + "\n")
        sys.stdout.flush()


def _reply(msg_id, result=None, error=None):
    with _stdout_lock:
        out = {"id": msg_id}
        if error is not None:
            out["error"] = str(error)
        else:
            out["result"] = result
        sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
        sys.stdout.flush()


def _guess_mime(data):
    if not data:
        return "application/octet-stream"
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "image/gif"
    return "image/jpeg"


class Service:
    def __init__(self):
        self.player = Player()
        self._wire()

    def _wire(self):
        p = self.player
        p.on_track_start = self._ev_start
        p.on_track_end = self._ev_end
        p.on_state = self._ev_state

    def _ev_start(self, track):
        _emit("track_start", {
            "index": self.player.index,
            "title": track.title, "artist": track.artist, "album": track.album,
            "duration": track.duration, "format": track.format,
            "sample_rate": track.sample_rate,
        })

    def _ev_end(self, track):
        _emit("track_end", {"index": self.player.index})

    def _ev_state(self, state):
        _emit("state", {"state": state})

    # ---------- 方法分发 ----------
    def handle(self, msg):
        mid = msg.get("id")
        method = msg.get("method", "")
        params = msg.get("params") or {}
        try:
            result = self._dispatch(method, params)
            _reply(mid, result=result)
        except PlaybackError as e:
            _reply(mid, error=str(e))
        except Exception as e:
            _reply(mid, error="{}: {}".format(type(e).__name__, e))

    def _dispatch(self, method, params):
        p = self.player
        m = {
            "list_devices": lambda: Player.list_devices(),
            "set_device": lambda: p.set_device(params.get("device")),
            "set_exclusive": lambda: p.set_exclusive(params.get("enabled")),
            "set_quality": lambda: p.set_quality(params.get("quality")),
            "get_quality": lambda: p.get_quality(),
            "add": lambda: p.add(params.get("paths", []), bool(params.get("recursive"))),
            "remove": lambda: p.remove(int(params.get("index", -1))),
            "move": lambda: p.move(int(params.get("src", -1)), int(params.get("dst", -1))),
            "clear": lambda: p.clear(),
            "play": lambda: p.play(params.get("index")),
            "pause": lambda: p.pause(),
            "resume": lambda: p.resume(),
            "toggle_pause": lambda: p.toggle_pause(),
            "stop": lambda: p.stop(),
            "next": lambda: p.next(),
            "previous": lambda: p.previous(),
            "seek": lambda: p.seek(float(params.get("seconds", 0))),
            "set_volume": lambda: p.set_volume(float(params.get("v", 0.8))),
            "mute": lambda: p.mute(),
            "unmute": lambda: p.unmute(),
            "toggle_mute": lambda: p.toggle_mute(),
            "set_mode": lambda: p.set_mode(params.get("mode")),
            "set_eq": lambda: p.set_eq(int(params.get("band", 0)), float(params.get("gain", 0))),
            "set_eq_all": lambda: p.set_eq_all(params.get("gains", [])),
            "set_eq_enabled": lambda: p.set_eq_enabled(params.get("enabled")),
            "set_replaygain": lambda: p.set_replaygain(params.get("enabled")),
            "set_preamp": lambda: p.set_preamp(float(params.get("db", 0))),
            "get_status": lambda: p.status(),
            "get_playlist": lambda: self._playlist(),
            "get_cover": lambda: self._cover(params.get("index")),
            "get_lyrics": lambda: p.get_lyrics(params.get("index")),
            "get_spectrum": lambda: p.get_spectrum(int(params.get("bands", 64))),
            "get_level": lambda: p.get_level(),
            "save_playlist": lambda: p.save_playlist(params.get("path")),
            "load_playlist": lambda: p.load_playlist(params.get("path")),
            "shutdown": lambda: self._shutdown(),
            "ping": lambda: {"pong": True},
        }
        if method not in m:
            raise PlaybackError("未知方法: " + method)
        return m[method]()

    def _playlist(self):
        out = []
        for i, t in enumerate(self.player.playlist):
            out.append({
                "index": i,
                "title": t.title, "artist": t.artist, "album": t.album,
                "duration": t.duration, "format": t.format,
                "sample_rate": t.sample_rate,
            })
        return out

    def _cover(self, index):
        data = self.player.get_cover(index)
        if not data:
            return None
        return {"mime": _guess_mime(data), "data": base64.b64encode(data).decode("ascii")}

    def _shutdown(self):
        self.player.shutdown()
        return {"ok": True}


def main():
    svc = Service()
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except Exception:
            _reply(None, error="JSON 解析失败")
            continue
        if msg.get("method") == "shutdown":
            svc.handle(msg)
            break
        svc.handle(msg)
    svc.player.shutdown()


if __name__ == "__main__":
    main()

# -*- coding: utf-8 -*-
"""Tonalume v3 命令行启动器（FFmpeg + WASAPI 引擎）。

用法：
    python cli.py                 # 交互式控制台
    python cli.py <命令> [<命令> ...]   # 依次执行后退出
"""

import sys

from player_core import Player, PlaybackError, PLAY_MODES, EQ_FREQS

MODE_ALIASES = {
    "seq": "sequence", "sequence": "sequence",
    "all": "repeat_all", "loop": "repeat_all", "repeat_all": "repeat_all",
    "one": "repeat_one", "repeat_one": "repeat_one",
    "shuffle": "shuffle", "random": "shuffle", "shuf": "shuffle",
}


def fmt_time(seconds):
    seconds = int(round(float(seconds or 0)))
    m, s = divmod(seconds, 60)
    return "{}:{:02d}".format(m, s)


def split_args(line):
    args = []
    cur = ""
    in_q = False
    for ch in line:
        if ch == '"':
            in_q = not in_q
        elif ch in (" ", "\t") and not in_q:
            if cur:
                args.append(cur)
                cur = ""
        else:
            cur += ch
    if cur:
        args.append(cur)
    return args


def print_help():
    print("""
命令：
  add <路径...> [-r]     添加文件/文件夹/通配符（-r 递归）
  list / ls              播放列表
  play [n]               播放（不带序号=当前或第一首）
  pause / resume / toggle / stop / next / prev
  seek <秒|mm:ss>        定位
  vol <0-100>            音量        mute 静音切换
  mode [seq|all|one|shuffle]
  eq                     查看 EQ     eq <段0-9> <dB> 设某段
  eq all <g0..g9>        一次设 10 段  eq on|off
  gain on|off            ReplayGain   preamp <dB>
  exclusive on|off       WASAPI 独占  quality [auto|44100|48000|96000|192000|384000]
  devices / device <id>  输出设备
  spectrum [n]           打印频谱    cover 保存当前封面
  lyrics                 打印当前歌词
  save <m3u> / load <m3u>  播放列表导入导出
  move <src> <dst>       移动列表项
  status / i             状态
  quit / q               退出
""")


def run_command(player, line):
    parts = split_args(line)
    if not parts:
        return True
    cmd = parts[0].lower()
    args = parts[1:]
    st = player.status()

    try:
        if cmd in ("help", "?"):
            print_help()

        elif cmd == "add":
            recursive = False
            paths = [a for a in args if a not in ("-r", "--recursive")]
            if len(paths) != len(args):
                recursive = True
            if not paths:
                print("用法: add <路径...> [-r]")
            else:
                n = player.add(paths, recursive=recursive)
                print("已添加 {} 首，共 {} 首".format(n, len(player.playlist)))

        elif cmd in ("list", "ls"):
            if not player.playlist:
                print("(列表为空)")
            else:
                for i, t in enumerate(player.playlist):
                    mark = ">" if i == player.index else " "
                    print(" {} {:>3}  {:<36}  {}  {}  {}".format(
                        mark, i, t.title[:36], t.artist or "-",
                        t.format.upper() if t.format else "-", fmt_time(t.duration)))

        elif cmd == "play":
            player.play(int(args[0]) if args else None)

        elif cmd in ("pause", "p"):
            player.pause()
            print("已暂停")

        elif cmd in ("resume", "r"):
            player.resume()
            print("已继续")

        elif cmd in ("toggle", "t"):
            player.toggle_pause()

        elif cmd in ("stop", "s"):
            player.stop()
            print("已停止")

        elif cmd in ("next", "n"):
            player.next()

        elif cmd in ("prev", "b"):
            player.previous()

        elif cmd == "seek":
            if not args:
                print("用法: seek <秒|mm:ss>")
                return True
            if ":" in args[0]:
                mm, ss = args[0].split(":", 1)
                sec = int(mm) * 60 + float(ss)
            else:
                sec = float(args[0])
            player.seek(sec)
            print("已跳转到", fmt_time(sec))

        elif cmd == "vol":
            if not args:
                print("当前音量:", int(round(player.get_volume() * 100)))
                return True
            v = int(args[0])
            player.set_volume(v / 100.0)
            print("音量:", v)

        elif cmd in ("mute", "m"):
            player.toggle_mute()
            print("已静音" if player.status()["muted"] else "已取消静音")

        elif cmd == "mode":
            if not args:
                print("当前模式:", player.get_mode())
            elif args[0].lower() in MODE_ALIASES:
                player.set_mode(MODE_ALIASES[args[0].lower()])
                print("模式:", player.get_mode())
            else:
                print("可选: seq / all / one / shuffle")

        elif cmd == "eq":
            if not args:
                print("EQ 段中心频率(Hz):", EQ_FREQS)
                print("EQ 增益(dB):", player.get_eq())
                print("启用:", player.status()["eq_enabled"])
            elif args[0] in ("on", "off"):
                player.set_eq_enabled(args[0] == "on")
                print("EQ:", "开" if args[0] == "on" else "关")
            elif args[0] == "all":
                gains = [float(g) for g in args[1:]]
                player.set_eq_all(gains)
                print("EQ:", player.get_eq())
            elif len(args) >= 2:
                player.set_eq(int(args[0]), float(args[1]))
                print("EQ 段 {} -> {} dB".format(args[0], args[1]))
            else:
                print("用法: eq [段 dB] / eq all <g0..g9> / eq on|off")

        elif cmd == "gain":
            if not args:
                print("ReplayGain:", "开" if player.status()["replaygain"] else "关")
            else:
                player.set_replaygain(args[0].lower() in ("on", "1", "true"))
                print("ReplayGain:", args[0])

        elif cmd == "preamp":
            if not args:
                print("用法: preamp <dB>")
            else:
                player.set_preamp(float(args[0]))
                print("预增益:", args[0], "dB")

        elif cmd == "exclusive":
            if not args:
                print("WASAPI 独占:", "开" if player.status()["exclusive"] else "关")
            else:
                player.set_exclusive(args[0].lower() in ("on", "1", "true"))
                print("WASAPI 独占:", args[0])

        elif cmd == "quality":
            if not args:
                print("音质(输出采样率):", player.get_quality(), "(可选: auto/44100/48000/96000/192000/384000)")
            else:
                player.set_quality(args[0])
                print("音质:", player.get_quality())

        elif cmd == "devices":
            for d in Player.list_devices():
                print("  {:>2}  {}  ({})".format(d["id"], d["name"], d["rate"]))

        elif cmd == "device":
            if not args:
                print("用法: device <id>")
            else:
                player.set_device(int(args[0]))
                print("输出设备已设为 id", args[0])

        elif cmd == "spectrum":
            bands = int(args[0]) if args else 16
            sp = player.get_spectrum(bands)
            bar = "".join("#" if v > 0.5 else ("+" if v > 0.2 else ("." if v > 0.05 else " ")) for v in sp)
            print("频谱[{}]:".format(bands), bar)

        elif cmd == "cover":
            data = player.get_cover()
            if data:
                import os
                out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "cover.jpg")
                os.makedirs(os.path.dirname(out), exist_ok=True)
                with open(out, "wb") as fh:
                    fh.write(data)
                print("已保存封面到", out, "({} 字节)".format(len(data)))
            else:
                print("当前曲目无封面")

        elif cmd == "lyrics":
            lr = player.get_lyrics()
            if not lr:
                print("当前曲目无歌词")
            else:
                print("来源:", lr["source"], "行数:", len(lr["lines"]))
                for t, txt in lr["lines"][:40]:
                    print("  [{}] {}".format(fmt_time(t), txt))

        elif cmd == "save":
            if args:
                player.save_playlist(args[0])
                print("已保存到", args[0])
            else:
                print("用法: save <m3u路径>")

        elif cmd == "load":
            if args:
                n = player.load_playlist(args[0])
                print("已导入 {} 首".format(n))
            else:
                print("用法: load <m3u路径>")

        elif cmd == "move":
            if len(args) >= 2:
                player.move(int(args[0]), int(args[1]))
            else:
                print("用法: move <src> <dst>")

        elif cmd in ("status", "i"):
            st = player.status()
            if st["track"]:
                print("▶ {}  [{} / {}]  ({}Hz {})".format(
                    st["track"], fmt_time(st["position"]), fmt_time(st["duration"]),
                    st["sample_rate"], (st["format"] or "").upper()))
                print("   {} - {}".format(st["artist"] or "未知艺术家", st["album"] or "未知专辑"))
            else:
                print("(未在播放)")
            print("   状态 {} · 列表 {}/{} · 模式 {} · 音量 {}%{} · 独占 {} · 音质 {} · ReplayGain {}".format(
                st["state"],
                (st["index"] + 1) if st["index"] >= 0 else 0,
                st["total"], st["mode"], int(round(st["volume"] * 100)),
                " · 静音" if st["muted"] else "",
                "开" if st["exclusive"] else "关",
                st.get("quality", "auto"),
                "开" if st["replaygain"] else "关"))

        else:
            print("未知命令:", cmd, "（输入 help 查看）")

    except PlaybackError as e:
        print("错误:", e)
    except (ValueError, IndexError):
        print("参数错误，输入 help 查看用法")
    return True


def main():
    player = Player()

    def on_start(track):
        print("▶ 正在播放:", track.title, "-", track.artist or "未知艺术家")

    player.on_track_start = on_start

    argv = sys.argv[1:]
    if argv:
        for line in argv:
            if line.lower() in ("quit", "exit", "q"):
                break
            run_command(player, line)
        player.shutdown()
        return

    print("Tonalume v3（输入 help 查看命令）")
    while True:
        try:
            line = input("music> ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            break
        if not line:
            continue
        if line.lower() in ("quit", "exit", "q"):
            break
        run_command(player, line)
    player.shutdown()


if __name__ == "__main__":
    main()

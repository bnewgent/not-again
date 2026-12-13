"""Makes a "what's new" video out of game footage.

    python tools/changelog/make_video.py tools/changelog/2026-12-12.json [--record]

The json says what to film (game test flags), which seconds to use and the text beside them.
Footage is kept in build/changelog and only filmed again with --record, or if it's missing.
Filming is silent and off screen. Needs ffmpeg and Pillow. Comes out as build/changelog_<json name>.mp4

Text: plain sentences that say what changed. No slogans, no ticket numbers.
"""
import json, subprocess, sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / "build" / "changelog"
GODOT = ROOT / "Godot_v4.7.2-stable_win64.exe"
W, H, FPS = 1920, 1080, 60
CW, CH, CX = 1280, 720, 592          # the footage
CY = (H - CH) // 2
TX, TW = 64, 480                     # the text column
BG, WHITE, GREY = "0x121316", (240, 240, 240), (178, 180, 186)
BOLD, PLAIN = "C:/Windows/Fonts/segoeuib.ttf", "C:/Windows/Fonts/segoeui.ttf"
STEMS = ("drums", "bass", "keys")
FADE = 0.3


def ff(*a):
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", *map(str, a)], capture_output=True, text=True)
    if r.returncode:
        sys.exit("[Fail] ffmpeg: " + r.stderr[-1500:])


def length(p):
    return float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(p)],
                                capture_output=True, text=True).stdout)


def film(name, flags):
    out = WORK / f"{name}.avi"
    print(f"[Info] filming {name}", flush=True)
    r = subprocess.run([str(GODOT), "--audio-driver", "Dummy", "--position", "20000,20000", "--fixed-fps", "60",
                        "--path", str(ROOT), "--write-movie", str(out), "--", f"--shot={WORK / (name + '.png')}", "--film", *flags.split()],
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600)
    if "SCRIPT ERROR" in r.stdout + r.stderr:
        sys.exit(f"[Fail] the game had script errors filming {name}")


def wrap(text, font, width):
    if "\n" in text:
        return [x for part in text.split("\n") for x in wrap(part, font, width)]
    lines, cur = [], ""
    for w in text.split():
        t = f"{cur} {w}".strip()
        if font.getlength(t) > width and cur:
            lines.append(cur)
            cur = w
        else:
            cur = t
    return lines + [cur]


def layer(path, items):
    """items: (lines, font, colour, x or None for centred, y, line height)"""
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for lines, font, col, x, y, lh in items:
        for i, s in enumerate(lines):
            d.text((x if x is not None else (W - font.getlength(s)) / 2, y + i * lh), s, font=font, fill=col)
    im.save(path)


def encode(out, inputs, graph, dur):
    ff(*inputs, "-filter_complex", graph, "-map", "[v]", "-map", "[a]", "-t", f"{dur:.3f}", "-r", FPS,
       "-c:v", "libx264", "-preset", "veryfast", "-crf", 12, "-pix_fmt", "yuv420p", "-c:a", "pcm_s16le", "-ar", 48000, "-ac", 2, out)


def card(out, items, dur):
    png = out.with_suffix(".png")
    layer(png, items)
    encode(out, ["-loop", 1, "-framerate", FPS, "-i", png],
           f"color={BG}:s={W}x{H}:r={FPS}[b];[b][0]overlay=shortest=0,fade=t=in:d={FADE}:c={BG},fade=t=out:st={dur - FADE}:d={FADE}:c={BG}[v];"
           f"anullsrc=r=48000:cl=stereo[a]", dur)


def section(i, s):
    out = WORK / f"part_{i}.mkv"
    hf, bf = ImageFont.truetype(BOLD, 62), ImageFont.truetype(PLAIN, 35)
    head = wrap(s["heading"], hf, TW)
    blocks = [wrap(c["text"], bf, TW) for c in s["clips"]]
    y = CY - 12
    layer(WORK / f"h_{i}.png", [(head, hf, WHITE, TX, y, 74)])
    y += len(head) * 74 + 40
    inputs, n = ["-loop", 1, "-framerate", FPS, "-i", WORK / f"h_{i}.png"], len(s["clips"])
    for k, b in enumerate(blocks):
        layer(WORK / f"t_{i}_{k}.png", [(b, bf, GREY, TX, y, 46)])
        y += len(b) * 46 + 28
        inputs += ["-loop", 1, "-framerate", FPS, "-i", WORK / f"t_{i}_{k}.png"]
    if y > H - 40:
        sys.exit(f"[Fail] too much text in '{s['heading']}'")
    g, starts, at = [], [], 0.0
    for k, c in enumerate(s["clips"]):
        d = c["to"] - c["from"]
        src = WORK / f"{c['shot']}.avi"
        if c["to"] > length(src):
            sys.exit(f"[Fail] {c['shot']} is only {length(src):.1f} s long")
        inputs += ["-ss", c["from"], "-t", d, "-i", src]
        j = n + 1 + k
        g.append(f"[{j}:v]scale={CW}:{CH}:flags=lanczos,setsar=1,fps={FPS},format=yuv420p[c{k}]")
        g.append(f"[{j}:a]aresample=48000,aformat=channel_layouts=stereo,volume={c.get('gain', 0)}dB,"
                 f"afade=t=in:d=0.08,afade=t=out:st={d - 0.15:.3f}:d=0.15,apad,atrim=0:{d:.3f}[s{k}]")
        starts.append(at)
        at += d
    g.append("".join(f"[c{k}][s{k}]" for k in range(n)) + f"concat=n={n}:v=1:a=1[clips][a]")
    g.append(f"color={BG}:s={W}x{H}:r={FPS}:d={at:.3f}[b];[b][clips]overlay={CX}:{CY}[o0];[o0][0]overlay[o1]")
    for k in range(n):
        g.append(f"[{k + 1}]format=rgba,fade=t=in:st={starts[k] + (0 if k == 0 else 0.1):.3f}:d={0.01 if k == 0 else 0.25}:alpha=1[t{k}];[o{k + 1}][t{k}]overlay[o{k + 2}]")
    g.append(f"[o{n + 1}]fade=t=in:d={FADE}:c={BG},fade=t=out:st={at - FADE:.3f}:d={FADE}:c={BG}[v]")
    encode(out, inputs, ";".join(g), at)
    return out


def main():
    spec_path = Path(sys.argv[1])
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    WORK.mkdir(parents=True, exist_ok=True)
    (WORK / ".gdignore").touch()
    for name, flags in spec["shots"].items():
        if "--record" in sys.argv or not (WORK / f"{name}.avi").exists():
            film(name, flags)
    big, sub, small = ImageFont.truetype(BOLD, 130), ImageFont.truetype(PLAIN, 46), ImageFont.truetype(PLAIN, 32)
    parts = [WORK / "part_open.mkv"]
    card(parts[0], [([spec["title"]], big, WHITE, None, 400, 0), ([spec["subtitle"]], sub, GREY, None, 580, 0)], 2.6)
    parts += [section(i, s) for i, s in enumerate(spec["sections"])]
    parts.append(WORK / "part_end.mkv")
    card(parts[-1], [([spec["title"]], big, WHITE, None, 420, 0), (spec.get("credits", []), small, GREY, None, 600, 44)], 2.8)
    lst = WORK / "parts.txt"
    lst.write_text("".join(f"file '{p.as_posix()}'\n" for p in parts))
    total = sum(length(p) for p in parts)
    out = ROOT / "build" / f"changelog_{spec_path.stem}.mp4"
    stems = [x for s in STEMS for x in ("-stream_loop", -1, "-i", ROOT / "music" / f"{spec['music']}_{s}.ogg")]
    ff("-f", "concat", "-safe", 0, "-i", lst, *stems, "-filter_complex",
       f"[1][2][3]amix=inputs=3:normalize=0,aresample=48000,volume={spec.get('music_db', -6)}dB,atrim=0:{total:.3f},afade=t=in:d=0.4,"
       f"afade=t=out:st={total - 2.5:.3f}:d=2.5[m];[0:a][m]amix=inputs=2:normalize=0:duration=first,loudnorm=I=-15:TP=-1.5:LRA=11,aresample=48000[a]",
       "-map", "0:v", "-map", "[a]", "-c:v", "libx264", "-preset", "slow", "-crf", 23, "-pix_fmt", "yuv420p",
       "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-t", f"{total:.3f}", out)
    print(f"[Pass] {out}  {length(out):.1f} s, {out.stat().st_size / 1e6:.0f} MB")


main()

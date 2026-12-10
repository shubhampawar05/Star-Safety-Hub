#!/usr/bin/env python3
"""Builds index.html for the Star Safety Hub demo from screenshots, measured boxes and VO timings.
Enforces the no-upscale rule: fails if any screenshot is ever shown above 1 source px per output px."""
import json, subprocess, sys

W, H = 1920, 1080          # composition = output size
NAT = 3840                 # screenshots are 3840x2160 (2x)
LEAD, TAIL = 0.6, 0.9      # silence before / after each VO line
FIX = {"STAR": "Star", "busy,": "Busy,", "dispatch": "Dispatch", "flag": "flags"}

def dur(f):
    return float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", f],
                                capture_output=True, text=True).stdout)

def cam(s, cx, cy):
    """transform (scale, x, y) that centres css point (cx,cy) at scale s, clamped to the frame"""
    x = min(0, max(W - W * s, W / 2 - s * cx))
    y = min(0, max(H - H * s, H / 2 - s * cy))
    return s, round(x, 1), round(y, 1)

def out_pt(c, px, py):
    s, x, y = c
    return round(s * px + x, 1), round(s * py + y, 1)

# ---- scenes: shots, camera moves (start->end), overlays (css px of the screenshot) ----
SC = [
    dict(id="intro", vo=1, kind="title", title="Star Safety Hub", sub="Lead to payment, in one place", bg="01-dashboard"),
    dict(id="dash", vo=2, shots=[("01-dashboard", 0, cam(1, 960, 540), cam(1.45, 1080, 300))],
         hl=[("01-dashboard", 1250, 162, 646, 119, 0.62)]),
    dict(id="leads", vo=3, shots=[("02-leads", 0, cam(1, 960, 540), cam(1.12, 900, 420)),
                                  ("03-lead-detail", 0.42, cam(1.05, 960, 520), cam(1.4, 760, 450))],
         redact=[("03-lead-detail", 283, 740, 240, 24)],
         hl=[("03-lead-detail", 264, 280, 1632, 40, 0.7)]),
    dict(id="pos", vo=4, shots=[("04-pos", 0, cam(1, 960, 540), cam(1.12, 900, 400)),
                                ("05-po-detail", 0.4, cam(1.05, 960, 520), cam(1.35, 1000, 430))],
         redact=[("05-po-detail", 283, 380, 330, 92), ("05-po-detail", 1084, 380, 430, 20),
                 ("05-po-detail", 283, 868, 900, 20), ("05-po-detail", 283, 942, 900, 20)],
         hl=[("05-po-detail", 264, 640, 1632, 60, 0.72)]),
    dict(id="queue", vo=5, shots=[("06-queue", 0, cam(1, 960, 540), cam(1.3, 1000, 600))],
         drag=("06-queue", 300, 787, 300, 701, 0.55)),
    dict(id="dispatch", vo=6, shots=[("07-dispatch", 0, cam(1, 960, 540), cam(1.45, 1200, 760))],
         hl=[("07-dispatch", 1585, 808, 90, 30, 0.6)]),
    dict(id="pay", vo=7, shots=[("08-payments", 0, cam(1, 960, 540), cam(1.35, 1240, 330))],
         hl=[("08-payments", 264, 296, 1632, 32, 0.62)]),
    dict(id="outro", vo=8, kind="title", title="Star Safety Hub", sub="Type it once. Every step fills in the next.", bg="08-payments"),
]

# ---- timing ----
t = 0.0
for s in SC:
    s["vod"] = dur(f"voiceover/vo{s['vo']}.wav")
    s["start"] = round(t, 2)
    s["dur"] = round(LEAD + s["vod"] + TAIL, 2)
    t += s["dur"]
TOTAL = round(t, 2)

# ---- no-upscale gate ----
worst = 0
for s in SC:
    for (img, _, a, b) in s.get("shots", []):
        eff = max(a[0], b[0]) * W / NAT      # output px per source px at the deepest zoom
        worst = max(worst, eff)
        if eff > 1.0:
            sys.exit(f"FAIL no-upscale: {img} reaches {eff:.2f} output px per source px")
print(f"no-upscale check: worst {worst:.3f} output px per source px (limit 1.0) PASS")

# ---- html ----
css = f"""
*{{margin:0;padding:0;box-sizing:border-box}}
html,body{{width:{W}px;height:{H}px;overflow:hidden;background:#f4f3ef}}
#root{{width:100%;height:100%;position:relative;font-family:Inter,sans-serif}}
.scene{{position:absolute;left:0;top:0;width:{W}px;height:{H}px;overflow:hidden;background:#f4f3ef}}
.shot{{position:absolute;left:0;top:0;width:{W}px;height:{H}px;transform-origin:0 0}}
.shot img{{position:absolute;left:0;top:0;width:{W}px;height:{H}px}}
.red{{position:absolute;background:#e6e4de;border-radius:4px}}
.hl{{position:absolute;border:3px solid #d9480f;border-radius:10px;box-shadow:0 0 0 6px rgba(217,72,15,.14);opacity:0}}
.cursor{{position:absolute;left:0;top:0;width:44px;height:44px;opacity:0}}
.ripple{{position:absolute;left:0;top:0;width:70px;height:70px;margin:-35px 0 0 -35px;border-radius:50%;border:3px solid #d9480f;opacity:0}}
.dragrow{{position:absolute;border:2px dashed #d9480f;border-radius:8px;background:rgba(217,72,15,.06);opacity:0}}
.tcard{{position:absolute;inset:0;background:rgba(20,22,28,.80)}}
.tbrand{{position:absolute;left:0;width:100%;top:380px;text-align:center}}
.logo{{display:inline-block;width:96px;height:96px;border-radius:22px;background:#d9480f;margin-bottom:34px;position:relative}}
.logo i{{position:absolute;left:24px;width:48px;height:7px;border-radius:4px;background:#fff}}
.ttl{{color:#fff;font-size:104px;font-weight:700;letter-spacing:-0.03em}}
.sub{{color:#c9c6bd;font-size:40px;margin-top:18px}}
#capbar{{position:absolute;left:50%;bottom:48px;width:1500px;margin-left:-750px;height:100px;border-radius:22px;background:rgba(20,22,28,.86)}}
.cap{{position:absolute;left:0;bottom:48px;width:100%;height:100px;line-height:100px;text-align:center;font-size:44px;font-weight:600;color:#fff;white-space:nowrap}}
.cap span{{color:#fff}}
"""

body, js, audio = [], [], []
trk = [10]
def ti():
    trk[0] += 1; return trk[0]

js.append("const tl=gsap.timeline({paused:true});")
for si, s in enumerate(SC):
    S, D = s["start"], s["dur"]
    sid = s["id"]
    if s.get("kind") == "title":
        body.append(f'<div id="{sid}" class="clip scene" data-start="{S}" data-duration="{D}" data-track-index="0">'
                    f'<div class="shot" id="{sid}_s"><img src="assets/{s["bg"]}.png"/></div><div class="tcard" id="{sid}_dim"></div>'
                    f'<div class="tbrand" id="{sid}_b"><div class="logo"><i style="top:30px"></i><i style="top:45px"></i><i style="top:60px"></i></div>'
                    f'<div class="ttl" id="{sid}_t">{s["title"]}</div><div class="sub" id="{sid}_u">{s["sub"]}</div></div></div>')
        js.append(f'tl.fromTo("#{sid}_s",{{scale:1}},{{scale:1.06,duration:{D},ease:"none"}},{S});')
        js.append(f'tl.fromTo("#{sid}_b",{{opacity:0,y:40}},{{opacity:1,y:0,duration:0.9,ease:"power3.out"}},{S+0.2});')
        js.append(f'tl.fromTo("#{sid}_u",{{opacity:0}},{{opacity:1,duration:0.6}},{S+0.7});')
        if si == len(SC) - 1:
            js.append(f'tl.to("#{sid}_b",{{opacity:0,duration:0.5}},{S+D-0.55});')
        audio.append(f'<audio id="sfx_{sid}" class="clip" src="sfx/{"whoosh-soft" if si == 0 else "impact-soft"}.wav" data-start="{S+0.15}" data-track-index="{ti()}" data-volume="{0.32 if si == 0 else 0.3}"></audio>')
    else:
        inner = []
        nshots = len(s["shots"])
        for k, (img, frac, a, b) in enumerate(s["shots"]):
            st = S + frac * D
            en = S + (s["shots"][k + 1][1] * D if k + 1 < nshots else D)
            ov = "".join(f'<div class="red" style="left:{x}px;top:{y}px;width:{w}px;height:{h}px"></div>' for (im, x, y, w, h) in s.get("redact", []) if im == img)
            hls = [h for h in s.get("hl", []) if h[0] == img]
            ov += "".join(f'<div class="hl" id="{sid}_hl{i}" style="left:{x-6}px;top:{y-6}px;width:{w+12}px;height:{h+12}px"></div>' for i, (im, x, y, w, h, f) in enumerate(hls))
            if s.get("drag") and s["drag"][0] == img:
                _, x0, y0, x1, y1, f = s["drag"]
                ov += f'<div class="dragrow" id="{sid}_dr" style="left:{x0-20}px;top:{y0-30}px;width:1630px;height:72px"></div>'
            inner.append(f'<div class="shot" id="{sid}_s{k}" style="opacity:{1 if k == 0 else 0}"><img src="assets/{img}.png"/>{ov}</div>')
            js.append(f'tl.fromTo("#{sid}_s{k}",{{scale:{a[0]},x:{a[1]},y:{a[2]}}},{{scale:{b[0]},x:{b[1]},y:{b[2]},duration:{round(en-st,2)},ease:"sine.inOut"}},{round(st,2)});')
            if k > 0:
                js.append(f'tl.to("#{sid}_s{k}",{{opacity:1,duration:0.45,ease:"power1.inOut"}},{round(st,2)});')
                audio.append(f'<audio id="sfx_{sid}_x{k}" class="clip" src="sfx/transition-swish.wav" data-start="{round(st,2)}" data-track-index="{ti()}" data-volume="0.22"></audio>')
            for i, (im, x, y, w, h, f) in enumerate(hls):
                ht = round(S + f * D, 2)
                js.append(f'tl.fromTo("#{sid}_hl{i}",{{opacity:0,scale:1.04}},{{opacity:1,scale:1,duration:0.35,ease:"power2.out"}},{ht});')
                audio.append(f'<audio id="sfx_{sid}_h{i}" class="clip" src="sfx/pop-soft.wav" data-start="{ht}" data-track-index="{ti()}" data-volume="0.35"></audio>')
            if s.get("drag") and s["drag"][0] == img:
                _, x0, y0, x1, y1, f = s["drag"]
                tc = round(S + f * D, 2)
                # camera at time of click: interpolate (sine ease ≈ use end state if near end); compute exactly at tc
                import math
                p = (tc - st) / (en - st); e = -(math.cos(math.pi * p) - 1) / 2
                c = (a[0] + (b[0] - a[0]) * e, a[1] + (b[1] - a[1]) * e, a[2] + (b[2] - a[2]) * e)
                p2 = min(1, (tc + 1.2 - st) / (en - st)); e2 = -(math.cos(math.pi * p2) - 1) / 2
                c2 = (a[0] + (b[0] - a[0]) * e2, a[1] + (b[1] - a[1]) * e2, a[2] + (b[2] - a[2]) * e2)
                sx, sy = out_pt(c, x0, y0); ex, ey = out_pt(c2, x1, y1)
                inner.append(f'<div class="ripple" id="{sid}_rp"></div><svg class="cursor" id="{sid}_cur" viewBox="0 0 24 24"><path d="M3 2l7.5 19 2.6-7.9L21 10.5z" fill="#111" stroke="#fff" stroke-width="1.6" stroke-linejoin="round"/></svg>')
                js.append(f'tl.set("#{sid}_cur",{{x:{sx+260},y:{sy+180}}},{S});')
                js.append(f'tl.to("#{sid}_cur",{{opacity:1,duration:0.25}},{tc-1.3});')
                js.append(f'tl.to("#{sid}_cur",{{x:{sx},y:{sy},duration:1.0,ease:"power2.inOut"}},{tc-1.1});')
                js.append(f'tl.fromTo("#{sid}_rp",{{x:{sx},y:{sy},scale:0.3,opacity:0.9}},{{scale:1.5,opacity:0,duration:0.5,ease:"power2.out"}},{tc});')
                js.append(f'tl.to("#{sid}_dr",{{opacity:1,duration:0.2}},{tc});')
                js.append(f'tl.to("#{sid}_dr",{{y:{y1-y0},duration:1.0,ease:"power2.inOut"}},{tc+0.2});')
                js.append(f'tl.to("#{sid}_cur",{{x:{ex},y:{ey},duration:1.0,ease:"power2.inOut"}},{tc+0.2});')
                js.append(f'tl.to("#{sid}_dr",{{opacity:0,duration:0.3}},{tc+1.6});')
                js.append(f'tl.to("#{sid}_cur",{{opacity:0,duration:0.3}},{tc+1.9});')
                audio.append(f'<audio id="sfx_{sid}_clk" class="clip" src="sfx/click-ui.wav" data-start="{tc}" data-track-index="{ti()}" data-volume="0.45"></audio>')
                audio.append(f'<audio id="sfx_{sid}_drop" class="clip" src="sfx/pop-bright.wav" data-start="{round(tc+1.2,2)}" data-track-index="{ti()}" data-volume="0.3"></audio>')
        body.append(f'<div id="{sid}" class="clip scene" data-start="{S}" data-duration="{D}" data-track-index="0" data-layout-allow-overflow>{"".join(inner)}</div>')
        if si > 0:
            audio.append(f'<audio id="sfx_{sid}_in" class="clip" src="sfx/transition-swish.wav" data-start="{max(0, S-0.15):.2f}" data-track-index="{ti()}" data-volume="0.2"></audio>')
    # scene crossfade-in (except first)
    if si > 0:
        js.append(f'tl.fromTo("#{sid}",{{opacity:0}},{{opacity:1,duration:0.35,ease:"power1.out"}},{S});')
    # voiceover
    audio.append(f'<audio id="vo{s["vo"]}" class="clip" src="voiceover/vo{s["vo"]}.wav" data-start="{round(S+LEAD,2)}" data-track-index="2" data-volume="1"></audio>')

# ---- captions (word-timed) ----
caps = []
bar_first = SC[1]["start"];
body.append(f'<div id="capbar" class="clip" data-start="{SC[1]["start"]+LEAD-0.1:.2f}" data-duration="{SC[-1]["start"]-SC[1]["start"]:.2f}" data-track-index="3"></div>')
for s in SC[1:-1]:
    words = json.load(open(f"voiceover/vo{s['vo']}.json"))
    for w in words:
        w["text"] = FIX.get(w["text"], w["text"])
    off = s["start"] + LEAD
    groups, cur = [], []
    for w in words:
        cur.append(w)
        if len(cur) >= 6 or w["text"][-1] in ".,:;" and len(cur) >= 3:
            groups.append(cur); cur = []
    if cur: groups.append(cur)
    for gi, g in enumerate(groups):
        gs = round(g[0]["start"] + off, 2)
        ge = round((groups[gi + 1][0]["start"] + off) if gi + 1 < len(groups) else (s["start"] + s["dur"] - 0.05), 2)
        cid = f'c_{s["id"]}_{gi}'
        spans = " ".join(f'<span id="{cid}_{i}">{w["text"]}</span>' for i, w in enumerate(g))
        caps.append(f'<div id="{cid}" class="clip cap" data-start="{gs}" data-duration="{round(ge-gs,2)}" data-track-index="4">{spans}</div>')
        for i, w in enumerate(g):
            js.append(f'tl.to("#{cid}_{i}",{{color:"#ffb38a",duration:0.06}},{round(w["start"]+off,2)});')
body += caps
js.append(f'tl.fromTo("#capbar",{{opacity:0}},{{opacity:1,duration:0.3}},{SC[1]["start"]+LEAD-0.1:.2f});')
js.append('window.__timelines["main"]=tl; tl.seek(0);')

import re
_dc = {}
def _add_dur(m):
    src = m.group(1)
    if src not in _dc: _dc[src] = round(dur(src), 3)
    return f'src="{src}" data-duration="{_dc[src]}"'
audio = [re.sub(r'src="([^"]+)"', _add_dur, a) for a in audio]
html = f"""<!doctype html>
<html lang="en" data-resolution="landscape">
<head><meta charset="UTF-8"/><meta name="viewport" content="width={W}, height={H}"/>
<script src="https://cdn.jsdelivr.net/npm/gsap@3.15.0/dist/gsap.min.js"></script>
<style>{css}</style></head>
<body>
<div id="root" data-composition-id="main" data-start="0" data-duration="{TOTAL}" data-fps="30" data-width="{W}" data-height="{H}">
{chr(10).join(body)}
{chr(10).join(audio)}
</div>
<script>
{chr(10).join(js)}
</script>
</body></html>
"""
open("index.html", "w").write(html)
json.dump([{k: s[k] for k in ("id", "start", "dur")} for s in SC], open("timing.json", "w"), indent=1)
print(f"wrote index.html  total {TOTAL}s")
for s in SC: print(f"  {s['id']:<9} {s['start']:6.2f}s  +{s['dur']:.2f}s")

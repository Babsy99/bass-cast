#!/usr/bin/env python3
"""Render the gyro-to-haptic pipeline video from bc-replay's CSV.

  swift run -c release --package-path native/BassCastCore bc-replay /tmp/pipeline.csv
  python3 native/tools/render_pipeline_video.py /tmp/pipeline.csv native/proof/gyro-to-haptic.mp4

Needs python3 with matplotlib + numpy, and ffmpeg. The CSV is produced by the real BassCastCore code path
(MotionPacket encode/decode -> GameSession -> FightModel -> HapticMapping -> HapticCommand encode/decode);
the phone motion in it is SIMULATED (scripted angler), which the video says on every frame.
"""
import csv, subprocess, sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

src, out = sys.argv[1], sys.argv[2]
speed = float(sys.argv[3]) if len(sys.argv) > 3 else 1.5
FPS, W, H, WINDOW = 30, 1280, 720, 10.0

rows = list(csv.DictReader(open(src)))
col = lambda k: np.array([float(r[k]) for r in rows])
t = col("t"); pitch = np.degrees(col("pitch")); rate = col("pitch_rate"); crank = col("crank"); dragk = col("drag_knob")
ten = col("tension_n"); dragn = col("drag_n"); inten = col("hap_intensity"); sharp = col("hap_sharpness")
pulse = col("hap_pulse_hz"); hout = col("hap_out"); stam = col("stamina"); bend = col("rod_bend"); bail = col("bail")
phase = [int(r["phase"]) for r in rows]
events = [(float(r["t"]), r["events"]) for r in rows if r["events"]]
events = [(et, e) for et, es in events for e in es.split("|") if e not in ("bass follows", "refused")]
PH = ["READY", "CASTING (bail held)", "LURE IN AIR", "RETRIEVE", "BITE", "FIGHT", "LANDED", "LOST"]

plt.rcParams.update({"font.size": 10, "axes.facecolor": "#0b1620", "figure.facecolor": "#05090d", "text.color": "white",
                     "axes.labelcolor": "#cfd8dc", "xtick.color": "#90a4ae", "ytick.color": "#90a4ae", "axes.edgecolor": "#37474f"})
fig = plt.figure(figsize=(W / 100, H / 100), dpi=100)
gs = fig.add_gridspec(4, 2, width_ratios=[3.1, 1], left=0.06, right=0.985, top=0.845, bottom=0.07, hspace=0.32, wspace=0.08)
axs = [fig.add_subplot(gs[i, 0]) for i in range(4)]
side = fig.add_subplot(gs[:, 1]); side.axis("off")
fig.text(0.06, 0.95, "Bass Cast  ·  gyro → haptic pipeline", fontsize=17, weight="bold")
fig.text(0.06, 0.912, "REPLAY OF A SIMULATED PHONE TRACE (scripted angler). No real iPhone was used.", fontsize=11, color="#ffb74d", weight="bold")
fig.text(0.06, 0.88, "Runs the real BassCastCore code: MotionPacket → wire → GameSession / FightModel → HapticMapping → HapticCommand → wire.", fontsize=9, color="#ffcc80")
spd = fig.text(0.985, 0.95, "%.1f× speed" % speed, fontsize=12, ha="right", color="#ffb74d", weight="bold")

l_pitch, = axs[0].plot([], [], color="#4fc3f7", lw=1.6, label="rod pitch (°)")
ax0b = axs[0].twinx(); l_rate, = ax0b.plot([], [], color="#ffd54f", lw=1.0, label="pitch rate (rad/s)")
axs[0].set_ylim(-20, 100); ax0b.set_ylim(-14, 14); ax0b.tick_params(colors="#ffd54f")
axs[0].set_ylabel("rod °"); axs[0].legend(loc="upper left", fontsize=8, facecolor="#0b1620"); ax0b.legend(loc="upper right", fontsize=8, facecolor="#0b1620")
l_crank, = axs[1].plot([], [], color="#81c784", lw=1.5, label="crank rev/s (swipe)")
l_dragk, = axs[1].plot([], [], color="#ce93d8", lw=1.2, ls="--", label="drag knob ×3")
l_bail, = axs[1].plot([], [], color="#ff8a65", lw=1.2, label="bail held")
axs[1].set_ylim(-0.2, 3.4); axs[1].set_ylabel("reel"); axs[1].legend(loc="upper left", fontsize=8, ncol=3, facecolor="#0b1620")
l_ten, = axs[2].plot([], [], color="#ef5350", lw=1.8, label="line tension (N)")
l_drag, = axs[2].plot([], [], color="#ce93d8", lw=1.0, ls="--", label="drag setting (N)")
axs[2].axhline(53.4, color="#ffffff", lw=0.8, ls=":"); axs[2].text(0.01, 0.80, "12 lb line breaks at 53.4 N", transform=axs[2].transAxes, fontsize=8, color="#eceff1")
axs[2].set_ylim(-2, 66); axs[2].set_ylabel("newtons"); axs[2].legend(loc="upper right", fontsize=8, facecolor="#0b1620")
l_out, = axs[3].plot([], [], color="#26c6da", lw=0.9, alpha=0.85, label="Taptic output (pulsed)")
l_int, = axs[3].plot([], [], color="#ffffff", lw=1.5, label="haptic intensity cmd")
l_sh, = axs[3].plot([], [], color="#ffb74d", lw=1.0, ls="--", label="sharpness")
axs[3].set_ylim(-0.05, 1.12); axs[3].set_ylabel("haptics"); axs[3].set_xlabel("game time (s)")
axs[3].legend(loc="upper left", fontsize=8, ncol=3, facecolor="#0b1620")
cursors = [a.axvline(0, color="#ffffff", lw=0.8, alpha=0.6) for a in axs]
ev_artists = []
side_txt = side.text(0.02, 0.98, "", va="top", fontsize=11, family="monospace", transform=side.transAxes)
big = side.text(0.02, 0.30, "", va="top", fontsize=20, weight="bold", transform=side.transAxes)
pipe = ("Pipeline per 10 ms frame\n"
        "  iPhone Core Motion 100 Hz\n"
        "  → MotionPacket (60 B, UDP)\n"
        "  → Mac GameSession.step\n"
        "  → FightModel: tension\n"
        "  → HapticMapping (pure fn)\n"
        "  → HapticCommand (45 B, UDP)\n"
        "  → Core Haptics player")
side.text(0.02, 0.17, pipe, va="top", fontsize=8.5, family="monospace", color="#b0bec5", transform=side.transAxes)

total = t[-1]
nframes = int(total / speed * FPS)
ff = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "%dx%d" % (W, H), "-r", str(FPS),
                       "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "medium", "-crf", "23", "-movflags", "+faststart", out],
                      stdin=subprocess.PIPE)
for fi in range(nframes):
    now = (fi + 1) / FPS * speed
    i1 = int(np.searchsorted(t, now)); i1 = max(1, min(i1, len(t)))
    i0 = int(np.searchsorted(t, now - WINDOW))
    x = t[i0:i1]
    lo, hi = max(0.0, now - WINDOW), max(WINDOW, now)
    for a in axs: a.set_xlim(lo, hi)
    ax0b.set_xlim(lo, hi)
    l_pitch.set_data(x, pitch[i0:i1]); l_rate.set_data(x, rate[i0:i1])
    l_crank.set_data(x, crank[i0:i1]); l_dragk.set_data(x, dragk[i0:i1] * 3); l_bail.set_data(x, bail[i0:i1] * 0.5)
    l_ten.set_data(x, ten[i0:i1]); l_drag.set_data(x, np.where(dragn[i0:i1] > 0, dragn[i0:i1], np.nan))
    l_out.set_data(x, hout[i0:i1]); l_int.set_data(x, inten[i0:i1]); l_sh.set_data(x, sharp[i0:i1])
    for c in cursors: c.set_xdata([now, now])
    for a in ev_artists: a.remove()
    ev_artists = []
    recent = []
    for et, e in events:
        if lo <= et <= now:
            for a in axs:
                ev_artists.append(a.axvline(et, color="#ffeb3b" if e in ("HOOKSET", "BITE") else ("#ff5252" if e == "BREAK-OFF" else "#78909c"), lw=1.0, alpha=0.8))
            ev_artists.append(axs[0].text(et + 0.08, 88, e, fontsize=8, color="#fff59d", rotation=0))
        if et <= now: recent.append("%6.2fs  %s" % (et, e))
    k = i1 - 1
    side_txt.set_text("t = %6.2f s\nphase: %s\n\nrod pitch %5.1f°\npitch rate %5.1f rad/s\ncrank %4.2f rev/s\ntension %5.1f N\nstamina %3.0f%%  bend %3.0f%%\nhaptic %3.0f%% @ %4.1f Hz\n\nevents:\n%s" % (
        now, PH[phase[k]], pitch[k], rate[k], crank[k], ten[k], stam[k] * 100, bend[k] * 100, inten[k] * 100, pulse[k],
        "\n".join(recent[-6:])))
    last = [e for et, e in events if now - 1.6 <= et <= now]
    big.set_text(last[-1] if last else "")
    big.set_color("#ff5252" if last and last[-1] == "BREAK-OFF" else "#ffeb3b")
    fig.canvas.draw()
    ff.stdin.write(fig.canvas.buffer_rgba().tobytes())
ff.stdin.close(); ff.wait()
print("wrote", out, "frames", nframes, "duration %.1f s" % (nframes / FPS))

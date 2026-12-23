#!/usr/bin/env python3
"""Generate plugin/statusline.gen.css: the hover race-track keyframes.

Tern's renderer has no clip-path, SVG masks or @property, so the effect is built from
background layers whose positions are animated. Each layer's position at every keyframe has
to be listed explicitly; that bookkeeping is what this script does.

    python3 tools/gen_statusline.py && tern plugin reload slateline
"""

from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "plugin" / "statusline.gen.css"
BAR = "html.tn-themed[data-theme='dark'] #widgetbar"
SEG = f"{BAR} .wg[data-plugin='powerline']"  # the powerline plugin's widgets

TIP = 12.0  # chevron depth (px)
HALF = 13.0  # half the 26px segment height (the widget bar's row)

# ── Race track ────────────────────────────────────────────────────────────────
# Two pixel comets orbit the hovered segment's outline half a lap apart, so one is always on
# the top edge heading right while the other is on the bottom heading left: the eye reads a
# rotation, not a back-and-forth. Each comet is a head and a stepped trail of 2px squares that
# follow the path exactly round every corner, and a soft glow hugs the edge under each head.
# The glow is tinted with the segment's text colour, so it stays a thin rim: a wider wash would
# fade the text into it (the narrow clock segment disappeared that way).
#
# The outline is eight pieces, drawn in two boxes:
#   own   (::before, x 0 → right edge, width varies)   P1 top, P6 bottom, P7–P8 its own arrow
#   next  (next segment's ::after, its x 0 → 12)        P2–P5: round the next arrow
# Every layer is in every keyframe; outside its own pieces it waits just beyond its box's edge.
# A position is (x %, x px, y px); x % only matters in the own box, whose width varies.
#
# The comets glide at the display's rate: keyframes land on every piece boundary any particle
# crosses and Tern interpolates linearly between them, which is exact since each piece is a
# straight line. (Before Tern 0.9.41's Metal renderer, frames arrived unevenly while agents
# streamed, so the comets stepped at 30 Hz to stay on beat; that's no longer needed.)
#
# Both animations stay attached and paused while idle, and only their play state follows the
# hover. Leaving a segment therefore freezes the comets where they are and fades them out, and
# an idle bar schedules no animation frames.

NOMINAL_BODY = 150.0  # body width the timing assumes; wider segments run a little faster
DIAG_LEN = (TIP**2 + (HALF - 1) ** 2) ** 0.5
PIECES = [NOMINAL_BODY, TIP, DIAG_LEN, DIAG_LEN, TIP, NOMINAL_BODY, DIAG_LEN, DIAG_LEN]
LOOP = sum(PIECES)
BOUNDS = [sum(PIECES[:i]) for i in range(len(PIECES) + 1)]
TOP, MID, BOTTOM = 1.0, HALF, 2 * HALF - 1  # centre lines of the 2px stroke

P = 2.0  # particle size
GAP = 2.8  # arc distance between particles
TRAIL = 9
COMETS = (0.0, LOOP / 2)
GLOW_W, GLOW_H = 40.0, 12.0  # hugs the edge: spills ~5px inward, never across the text
DURATION = "3.2s"


def piece_at(s):
    s %= LOOP
    for i in range(len(PIECES)):
        if s < BOUNDS[i + 1]:
            return i, (s - BOUNDS[i]) / PIECES[i]
    return len(PIECES) - 1, 1.0


def mix(a, b, u):
    return a + (b - a) * u


def turn(i, u, first, last):
    """Progress 0 → 1 through pieces first..last, by arc length."""
    return (BOUNDS[i] + u * PIECES[i] - BOUNDS[first]) / (BOUNDS[last + 1] - BOUNDS[first])


def along_body(u, size):
    """Centre at x = 12 + u·(W − 12) as a background position for a layer `size` wide."""
    return 100 * u, TIP * (1 - u) + u * size - size / 2


def own_box(i, u, size):
    half, out = size / 2, size / 2 + 1  # out: just past the right edge
    if i == 0:
        return (*along_body(u, size), TOP - half)
    if i == 5:
        return (*along_body(1 - u, size), BOTTOM - half)
    if i == 1:
        return (100, mix(half, half + out, u), TOP - half)
    if i in (2, 3):
        return (100, half + out, mix(TOP, BOTTOM, turn(i, u, 2, 3)) - half)
    if i == 4:
        return (100, mix(half + out, half, u), BOTTOM - half)
    if i == 6:
        return (0, mix(TIP, 0, u) - half, mix(BOTTOM, MID, u) - half)
    return (0, mix(0, TIP, u) - half, mix(MID, TOP, u) - half)


def glow_box(i, u):
    """Light spill centred on the head; slides down the right end and up the left end at turns."""
    top, bottom = TOP - GLOW_H / 2, BOTTOM - GLOW_H / 2
    if i == 0:
        return (*along_body(u, GLOW_W), top)
    if i == 5:
        return (*along_body(1 - u, GLOW_W), bottom)
    if i in (1, 2, 3, 4):
        return (*along_body(1, GLOW_W), mix(top, bottom, turn(i, u, 1, 4)))
    return (*along_body(0, GLOW_W), mix(bottom, top, turn(i, u, 6, 7)))


def next_box(i, u, size):
    """The next segment's arrow, x 0 → 12; parked just left of it otherwise."""
    half, park = size / 2, -size / 2 - 1
    if i == 1:
        cx, cy = mix(0, TIP, u), TOP
    elif i == 2:
        cx, cy = mix(TIP, 0, u), mix(TOP, MID, u)
    elif i == 3:
        cx, cy = mix(0, TIP, u), mix(MID, BOTTOM, u)
    elif i == 4:
        cx, cy = mix(TIP, 0, u), BOTTOM
    elif i == 0:
        cx, cy = mix(park, 0, u), TOP
    elif i == 5:
        cx, cy = mix(0, park, u), BOTTOM
    else:
        cx, cy = park, mix(BOTTOM, TOP, turn(i, u, 6, 7))
    return (0, cx - half, cy - half)


def fmt(p):
    xp, xx, y = p
    x = f"{xx:.1f}px" if abs(xp) < 1e-9 else f"calc({xp:.2f}% + {xx:.1f}px)"
    return f"{x} {y:.1f}px".replace(".0px", "px")


def particles():
    """(arc offset, alpha) for every particle, comets interleaved."""
    for start in COMETS:
        for k in range(TRAIL):
            yield start - k * GAP, (1 - k / TRAIL) ** 1.7


def orbit(name, layers, static):
    """layers: (arc offset, mapper(i, u)) pairs; a keyframe wherever any layer crosses a piece boundary."""
    times = {0.0, 1.0}
    for offset, _ in layers:
        for b in BOUNDS[:-1]:
            times.add(round(((b - offset) % LOOP) / LOOP, 5))
    out = [f"@keyframes {name} {{"]
    for t in sorted(times):
        values = [fmt(mapper(*piece_at(t * LOOP + offset))) for offset, mapper in layers] + static
        out.append(f"    {t * 100:.3f}% {{ background-position: {', '.join(values)}; }}")
    out.append("}")
    return "\n".join(out)


def square(color, alpha):
    c = f"rgb(from var({color}) r g b / {alpha:.2f})"
    return f"linear-gradient({c}, {c})"


def glow(color):
    return f"radial-gradient(closest-side, rgb(from var({color}) r g b / 14%), transparent)"


def line(color):
    return f"linear-gradient(var({color}), var({color}))"


def diagonal(direction, color):
    v = f"var({color})"
    return f"linear-gradient({direction}, transparent calc(50% - 0.6px), {v} calc(50% - 0.6px), {v} calc(50% + 0.6px), transparent calc(50% + 0.6px))"


def track(name, selector, run, mapper, static_images, static_sizes, static_pos, glows=False):
    """The rule (layers, paused animation) and keyframes for one box."""
    parts = list(particles())
    layers = [(off, (lambda i, u, m=mapper: m(i, u, P))) for off, _ in parts]
    images = [square(run, a) for _, a in parts]
    sizes = [f"{P:g}px {P:g}px"] * len(parts)
    if glows:
        layers += [(start, glow_box) for start in COMETS]
        images += [glow(run)] * len(COMETS)
        sizes += [f"{GLOW_W:g}px {GLOW_H:g}px"] * len(COMETS)
    first = [fmt(m(*piece_at(off))) for off, m in layers] + static_pos
    nl = ",\n        "
    rule = f"""{selector} {{
    background-image:
        {nl.join(images + static_images)};
    background-size: {", ".join(sizes + static_sizes)};
    background-position: {", ".join(first)};
    background-repeat: no-repeat;
    animation: {name} {DURATION} linear infinite;
    animation-play-state: paused;
}}"""
    return rule + "\n\n" + orbit(name, layers, static_pos)


SEG_ON = f"{SEG}:is(:hover, :focus-visible, .open)"
NEXT = ".wg[data-plugin='powerline']::after"

race = "\n\n".join([
    track(
        "slOrbitOwn", f"{SEG}::before", "--sl-run", own_box,
        [line("--sl-track"), line("--sl-track"),
         diagonal("to bottom right", "--sl-track"), diagonal("to top right", "--sl-track")],
        ["calc(100% - 12px) 1px", "calc(100% - 12px) 1px", f"12px {HALF:g}px", f"12px {HALF:g}px"],
        ["12px 0px", "12px calc(100% + 0px)", "0px 0px", f"0px {HALF:g}px"],
        glows=True,
    ),
    track(
        "slOrbitNext", f"{SEG} + .wg-host + {NEXT}", "--sl-prev-run", next_box,
        [line("--sl-prev-track"), diagonal("to bottom right", "--sl-prev-track"),
         diagonal("to top right", "--sl-prev-track"), line("--sl-prev-track")],
        ["12px 1px", f"12px {HALF:g}px", f"12px {HALF:g}px", "12px 1px"],
        ["0px 0px", "0px 0px", f"0px {HALF:g}px", "0px calc(100% + 0px)"],
    ),
    f"""{SEG_ON}::before,
{SEG_ON} + .wg-host + {NEXT} {{
    opacity: 1;
    animation-play-state: running;
}}""",
])


OUT.write_text(
    "/* Generated by tools/gen_statusline.py — edit the script, not this file. */\n\n"
    + race
    + "\n"
)
print(f"wrote {OUT} ({OUT.stat().st_size // 1024} KB)")

#!/usr/bin/env python3
"""Compare the RTL simulation output against a Python golden model.

Golden model: the same 3x3 average the RTL implements, including its
(sum * 28) >> 8 approximation of divide-by-9, evaluated at every pixel
whose full 3x3 neighbourhood is inside the 128x128 image.

Because the engine's address, pixel register, window shift and output
register all update in one clocked block, the filtered data may land at
a small fixed offset from its nominal address. This script measures
that: it reports the match at zero offset and searches offsets in
[-4, +4] x [-4, +4] for the alignment that matches best.

Usage (from the repository root, after running the testbench):
    python3 sim/compare_output.py
Writes sim/verification_summary.txt and sim/verification_triptych.png.
"""
import os
import struct
import sys
import zlib

W = H = 128
SIM_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_DIR = os.path.dirname(SIM_DIR)
sys.path.insert(0, SIM_DIR)
from coe_to_hex import read_coe  # noqa: E402


def golden(img):
    """(sum * 28) >> 8 over the 3x3 neighbourhood; 0 where undefined."""
    out = [[0] * W for _ in range(H)]
    for r in range(1, H - 1):
        for c in range(1, W - 1):
            s = sum(img[r + dr][c + dc] for dr in (-1, 0, 1) for dc in (-1, 0, 1))
            out[r][c] = (s * 28) >> 8
    return out


def score(rtl, gold, written, dr, dc):
    """Exact-match fraction and MAE of rtl[r][c] vs gold[r+dr][c+dc]."""
    n = exact = 0
    abs_err = 0
    max_err = 0
    for r in range(H):
        for c in range(W):
            if not written[r][c]:
                continue
            gr, gc = r + dr, c + dc
            if not (1 <= gr < H - 1 and 1 <= gc < W - 1):
                continue
            err = abs(rtl[r][c] - gold[gr][gc])
            n += 1
            exact += err == 0
            abs_err += err
            max_err = max(max_err, err)
    return n, exact, (abs_err / n if n else 0.0), max_err


def write_png(path, rows):
    """rows: list of rows of (r, g, b) tuples. Minimal PNG writer."""
    height, width = len(rows), len(rows[0])
    raw = b"".join(b"\x00" + bytes(px for rgb in row for px in rgb) for row in rows)

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw))
           + chunk(b"IEND", b""))
    open(path, "wb").write(png)


def triptych(img, gold, rtl, written):
    """Input | golden | RTL output, each scaled x3, side by side."""
    scale, gap = 3, 6
    panels = []
    for src, mask in ((img, None), (gold, None), (rtl, written)):
        panels.append([[((src[r][c],) * 3 if mask is None or mask[r][c]
                         else (255, 0, 0)) for c in range(W)] for r in range(H)])
    rows = []
    for r in range(H):
        row = []
        for p, panel in enumerate(panels):
            if p:
                row.extend([(255, 255, 255)] * gap)
            for c in range(W):
                row.extend([panel[r][c]] * scale)
        rows.extend([row] * scale)
    return rows


def main():
    coe = os.path.join(REPO_DIR, "data", "input_image_128x128.coe")
    dump = os.path.join(SIM_DIR, "rtl_output.hex")
    if not os.path.exists(dump):
        sys.exit("sim/rtl_output.hex not found - run the testbench first")

    flat = read_coe(coe)
    img = [flat[r * W:(r + 1) * W] for r in range(H)]
    tokens = []
    for line in open(dump):
        tokens.extend(line.split("//")[0].split())
    # Uninitialised (x/z) values are possible: the RTL never resets its
    # line buffers, so the first written pixel can be unknown in
    # simulation (on the FPGA the registers power up at zero). Count
    # them, treat them as 0 for scoring, and report them.
    unknown = [(i // W, i % W) for i, tok in enumerate(tokens)
               if "x" in tok or "z" in tok]
    rtl_flat = [0 if ("x" in tok or "z" in tok) else int(tok, 16)
                for tok in tokens]
    if len(rtl_flat) != W * H:
        sys.exit(f"expected 16384 RTL values, found {len(rtl_flat)}")
    rtl = [rtl_flat[r * W:(r + 1) * W] for r in range(H)]

    # The engine gates writes to 2 <= x,y < 126 and writes address
    # (y-1, x-1), so the written region is rows/cols 1..124.
    written = [[1 <= r <= 124 and 1 <= c <= 124 for c in range(W)]
               for r in range(H)]
    gold = golden(img)

    lines = []
    n, exact, mae, mx = score(rtl, gold, written, 0, 0)
    lines.append(f"written region compared : {n} pixels (rows/cols 1..124)")
    lines.append(f"zero offset             : {exact}/{n} exact "
                 f"({100.0 * exact / n:.2f}%), MAE {mae:.3f}, max err {mx}")

    best = None
    for dr in range(-4, 5):
        for dc in range(-4, 5):
            n, exact, mae, mx = score(rtl, gold, written, dr, dc)
            key = (exact, -mae)
            if best is None or key > best[0]:
                best = (key, dr, dc, n, exact, mae, mx)
    _, dr, dc, n, exact, mae, mx = best
    lines.append(f"best offset (dr={dr:+d}, dc={dc:+d}) : {exact}/{n} exact "
                 f"({100.0 * exact / n:.2f}%), MAE {mae:.3f}, max err {mx}")
    lines.append("meaning: rtl_output[r][c] equals the golden 3x3 average "
                 f"centred at (r{dr:+d}, c{dc:+d})")
    lines.append(f"unknown (x/z) pixels    : {len(unknown)}"
                 + (f" at {unknown}" if unknown else ""))

    summary = "\n".join(lines) + "\n"
    print(summary, end="")
    open(os.path.join(SIM_DIR, "verification_summary.txt"), "w").write(summary)
    write_png(os.path.join(SIM_DIR, "verification_triptych.png"),
              triptych(img, gold, rtl, written))
    print("wrote sim/verification_summary.txt and sim/verification_triptych.png")


if __name__ == "__main__":
    main()

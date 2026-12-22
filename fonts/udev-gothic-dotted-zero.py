#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["fonttools"]
# ///
"""UDEV Gothic 35NF の斜線の 0 を、JetBrains Mono の点の 0 に差し替えたフォントを作る。

UDEV Gothic は JetBrains Mono の字形を拡大して使っているが、0 だけは斜線の形にしてある。
Alacritty は OpenType の機能 (zero) を切り替えられないので、字形そのものを差し替える。

JetBrains Mono の斜線の 0 (zero.zero) と UDEV Gothic の 0 は点の数と並びが同じなので、
その対応から拡大と移動の量を最小二乗で求め、同じ変換を点の 0 (zero) にかけて移植する。

できたフォントは別名 "UDEV Gothic 35NF DottedZero" にする (OFL では改変版に元の名前を使えない)。
UDEV Gothic を更新したら、もう一度実行する。

    ./fonts/udev-gothic-dotted-zero.py            # ~/Library/Fonts に書き出す
    ./fonts/udev-gothic-dotted-zero.py OUT_DIR
"""

import sys
from pathlib import Path

from fontTools.ttLib import TTFont
from fontTools.ttLib.tables import ttProgram

FONTS_DIR = Path.home() / "Library/Fonts"
STYLES = ["Regular", "Bold", "Italic", "BoldItalic"]
OLD_FAMILY, NEW_FAMILY = "UDEV Gothic 35NF", "UDEV Gothic 35NF DottedZero"
OLD_PS, NEW_PS = "UDEVGothic35NF", "UDEVGothic35NFDottedZero"


def fit_axis(src, dst):
    """dst = a * src + b となる a, b を最小二乗で求める。"""
    n = len(src)
    mean_s, mean_d = sum(src) / n, sum(dst) / n
    var = sum((s - mean_s) ** 2 for s in src)
    a = sum((s - mean_s) * (d - mean_d) for s, d in zip(src, dst)) / var
    return a, mean_d - a * mean_s


def patch(style: str, out_dir: Path) -> Path:
    jb = TTFont(FONTS_DIR / f"JetBrainsMono-{style}.ttf")
    ud = TTFont(FONTS_DIR / f"UDEVGothic35NF-{style}.ttf")
    jb_glyf, ud_glyf = jb["glyf"], ud["glyf"]

    # 位置合わせ: JetBrains Mono の斜線の 0 → UDEV Gothic の 0
    src, _, _ = jb_glyf["zero.zero"].getCoordinates(jb_glyf)
    dst, _, _ = ud_glyf["zero"].getCoordinates(ud_glyf)
    if len(src) != len(dst):
        sys.exit(f"{style}: 0 の点の数が合わない ({len(src)} != {len(dst)})")
    ax, bx = fit_axis([p[0] for p in src], [p[0] for p in dst])
    ay, by = fit_axis([p[1] for p in src], [p[1] for p in dst])
    err = max(
        max(abs(ax * s[0] + bx - d[0]), abs(ay * s[1] + by - d[1]))
        for s, d in zip(src, dst)
    )
    if err > 3:
        sys.exit(f"{style}: 位置合わせのずれが大きすぎる ({err:.1f} units)")

    # 点の 0 を移植する
    glyph = jb_glyf["zero"]
    glyph.expand(jb_glyf)
    coords = glyph.coordinates
    for i, (x, y) in enumerate(coords):
        coords[i] = (round(ax * x + bx), round(ay * y + by))
    glyph.program = ttProgram.Program()  # JetBrains Mono のヒントは座標が変わると合わないので捨てる
    glyph.program.fromBytecode(b"")
    ud_glyf["zero"] = glyph
    ud_glyf["zero"].recalcBounds(ud_glyf)
    adv, _ = ud["hmtx"]["zero"]
    ud["hmtx"]["zero"] = (adv, ud_glyf["zero"].xMin)

    # 名前を変える
    for rec in ud["name"].names:
        text = rec.toUnicode()
        new = text.replace(OLD_FAMILY, NEW_FAMILY).replace(OLD_PS, NEW_PS)
        if new != text:
            rec.string = new

    out = out_dir / f"{NEW_PS}-{style}.ttf"
    ud.save(out)
    print(f"{style}: ずれ最大 {err:.2f} units -> {out}")
    return out


def main():
    out_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else FONTS_DIR
    out_dir.mkdir(parents=True, exist_ok=True)
    for style in STYLES:
        patch(style, out_dir)


if __name__ == "__main__":
    main()

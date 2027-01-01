#!/usr/bin/env python3
"""Mask the off-white corners of the orange Arc Node Installer icon.

The source PNG is RGB with an opaque light background outside the rounded
square. This writes an RGBA PNG whose exterior is transparent, including a
soft edge so Finder and the Dock do not show a white box.
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path


def _die(message: str) -> None:
    print(f"[mask-app-icon][ERROR] {message}", file=sys.stderr)
    raise SystemExit(1)


def _read_png(path: Path) -> tuple[int, int, list[bytearray]]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        _die(f"Not a PNG: {path}")
    pos = 8
    width = height = color = None
    raw = b""
    while pos < len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, bit_depth, color = struct.unpack(">IIBB", chunk[:10])
            if bit_depth != 8 or color not in (2, 6):
                _die("Expected an 8-bit RGB or RGBA PNG.")
        elif ctype == b"IDAT":
            raw += chunk
        elif ctype == b"IEND":
            break
    if width is None or height is None or color is None:
        _die("PNG is missing IHDR.")
    decoded = zlib.decompress(raw)
    bpp = 4 if color == 6 else 3
    stride = width * bpp
    rows: list[bytearray] = []
    offset = 0
    prev = bytearray(stride)
    for _y in range(height):
        filter_type = decoded[offset]
        offset += 1
        row = bytearray(decoded[offset : offset + stride])
        offset += stride
        if filter_type == 1:
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + left) & 255
        elif filter_type == 2:
            for x in range(stride):
                row[x] = (row[x] + prev[x]) & 255
        elif filter_type == 3:
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + ((left + prev[x]) // 2)) & 255
        elif filter_type == 4:
            for x in range(stride):
                a = row[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                estimate = a + b - c
                pa, pb, pc = abs(estimate - a), abs(estimate - b), abs(estimate - c)
                predictor = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                row[x] = (row[x] + predictor) & 255
        elif filter_type != 0:
            _die(f"Unsupported PNG filter {filter_type}.")
        rows.append(row)
        prev = row
    if bpp == 3:
        rgba_rows = []
        for row in rows:
            rgba = bytearray(width * 4)
            for x in range(width):
                src = x * 3
                dst = x * 4
                rgba[dst : dst + 3] = row[src : src + 3]
                rgba[dst + 3] = 255
            rgba_rows.append(rgba)
        rows = rgba_rows
    return width, height, rows


def _write_png(path: Path, width: int, height: int, rows: list[bytearray]) -> None:
    raw = bytearray()
    for row in rows:
        raw.append(0)
        raw.extend(row)
    compressed = zlib.compress(bytes(raw), 9)

    def chunk(tag: bytes, payload: bytes) -> bytes:
        return (
            struct.pack(">I", len(payload))
            + tag
            + payload
            + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
        )

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", compressed) + chunk(b"IEND", b"")
    )


def _pixel(rows: list[bytearray], x: int, y: int) -> tuple[int, int, int, int]:
    i = x * 4
    row = rows[y]
    return row[i], row[i + 1], row[i + 2], row[i + 3]


def _set_alpha(rows: list[bytearray], x: int, y: int, alpha: int) -> None:
    rows[y][x * 4 + 3] = alpha


def mask_icon(src: Path, dest: Path) -> None:
    width, height, rows = _read_png(src)
    corners = [
        _pixel(rows, 0, 0),
        _pixel(rows, width - 1, 0),
        _pixel(rows, 0, height - 1),
        _pixel(rows, width - 1, height - 1),
    ]
    bg = tuple(sum(channel[i] for channel in corners) // 4 for i in range(3))

    def distance_to_bg(x: int, y: int) -> int:
        r, g, b, _a = _pixel(rows, x, y)
        return abs(r - bg[0]) + abs(g - bg[1]) + abs(b - bg[2])

    # Flood-fill the connected light background from the image border.
    seen = [[False] * width for _ in range(height)]
    stack = [(x, 0) for x in range(width)] + [(x, height - 1) for x in range(width)]
    stack += [(0, y) for y in range(height)] + [(width - 1, y) for y in range(height)]
    background = [[False] * width for _ in range(height)]
    while stack:
        x, y = stack.pop()
        if x < 0 or y < 0 or x >= width or y >= height or seen[y][x]:
            continue
        seen[y][x] = True
        if distance_to_bg(x, y) > 48:
            continue
        background[y][x] = True
        stack.extend(((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)))

    for y in range(height):
        for x in range(width):
            if background[y][x]:
                _set_alpha(rows, x, y, 0)

    # Peel the pale matte fringe. Repeat so newly cleared pixels expose the
    # next light rim pixel instead of leaving a white halo on dark Finder views.
    for _pass in range(4):
        clear: list[tuple[int, int]] = []
        for y in range(height):
            for x in range(width):
                if _pixel(rows, x, y)[3] == 0:
                    continue
                touches_clear = False
                for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if nx < 0 or ny < 0 or nx >= width or ny >= height or _pixel(rows, nx, ny)[3] == 0:
                        touches_clear = True
                        break
                if not touches_clear:
                    continue
                r, g, b, _a = _pixel(rows, x, y)
                if r < 40 and g < 40 and b < 40:
                    continue
                if r < 200 or g > 130 or b > 60:
                    clear.append((x, y))
        if not clear:
            break
        for x, y in clear:
            _set_alpha(rows, x, y, 0)

    dest.parent.mkdir(parents=True, exist_ok=True)
    _write_png(dest, width, height, rows)


def main() -> None:
    if len(sys.argv) != 3:
        _die("Usage: mask-app-icon.py <source.png> <dest.png>")
    mask_icon(Path(sys.argv[1]), Path(sys.argv[2]))


if __name__ == "__main__":
    main()

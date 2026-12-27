"""Prints the text on stdin (or the arguments) as a label on the Poooli L2.

Over its Bluetooth serial port (RFCOMM), no pairing needed. The protocol is
MiniXC/poooli's: set up, the paper's width, then each row as an LZO1X-1
compressed bitmap XORed with 0x0D, then a feed. The library's rows are 384
dots, its 203 dpi printer's; the L2 is 300 dpi and prints 576 (measured: a
640-dot strip lost everything past 570 or so). It prints about 10 mm/s and
drops what it has not printed when the connection closes, so the connection
stays open until it is done.

    echo hi | label
    label "Flour" "2026-12-27"     # one line each
    label --preview < notes.txt    # writes label.png, prints nothing

The text is wrapped to the paper, made as large as fits in a few lines,
each line centered on its own ink, and the block given the same margin
above and below.
"""

import os
import socket
import sys
import time

import lzo
from PIL import Image, ImageDraw, ImageFont

PRINTER = os.environ.get("LABEL_PRINTER", "03:DA:27:7F:1D:78")

INITIALIZE = b"\x1b\x1cset mm\x05\x08"
PAPER_WIDTH = b"\x10\x7e\x68\x79\x7a\xed\x09"
BMP = b"\x10\x7b\x3d\x3d"
FEED = b"\x16\x16\x0c\x57\x0d"
WIDTH = 576
# 10 mm/s at 300 dpi.
ROWS_PER_SECOND = 118
KEY16 = 13 * 256 + 13
KEY32 = ((13 * 256 + 13) * 256 + 13) * 256 + 13

MARGIN = 36
LARGEST, SMALLEST = 108, 30


def ink(font, text):
    """The text's ink box: (left, top, right, bottom) from its origin."""
    return ImageDraw.Draw(Image.new("1", (1, 1))).textbbox((0, 0), text, font=font)


def wrap(font, paragraph, room):
    """Greedy word wrap; None when a single word is wider than the paper."""
    lines, line = [], ""
    for word in paragraph.split():
        candidate = f"{line} {word}".strip()
        left, _, right, _ = ink(font, candidate)
        if right - left <= room:
            line = candidate
            continue
        left, _, right, _ = ink(font, word)
        if right - left > room:
            return None
        lines.append(line)
        line = word
    return lines + [line]


def layout(text):
    """The largest font the text fits at in a few lines, and its lines.

    A few: the lines given, or three when wrapping makes more. Text that
    can't be made that short is set as small as it goes, in however many
    lines that takes.
    """
    paragraphs = text.split("\n")
    most = max(len(paragraphs), 3)
    smallest = None
    for size in range(LARGEST, SMALLEST - 1, -2):
        font = ImageFont.load_default(size=size)
        lines = []
        for paragraph in paragraphs:
            wrapped = wrap(font, paragraph, WIDTH - 2 * MARGIN)
            if wrapped is None:
                break
            lines += wrapped
        else:
            if len(lines) <= most:
                return font, lines
            smallest = (font, lines)
    if smallest is None:
        sys.exit(f"label: a word is too long for the paper even at {SMALLEST}px")
    return smallest


def render(text):
    font, lines = layout(text)
    ascent, descent = font.getmetrics()
    pitch = ascent + descent + ascent // 4
    # Each line's ink, at its place in the block; blank lines keep their room.
    placed = []
    for i, line in enumerate(lines):
        if line:
            left, top, right, bottom = ink(font, line)
            placed.append((line, left, right, i * pitch + top, i * pitch + bottom, i * pitch))
    if not placed:
        sys.exit("label: nothing to print")
    block_top = min(p[3] for p in placed)
    block_bottom = max(p[4] for p in placed)
    height = block_bottom - block_top + 2 * MARGIN
    image = Image.new("1", (WIDTH, height), 1)
    draw = ImageDraw.Draw(image)
    for line, left, right, _, _, y in placed:
        x = (WIDTH - (right - left)) // 2 - left
        draw.text((x, MARGIN - block_top + y), line, font=font, fill=0)
    return image


def rows(image):
    width_bytes = WIDTH // 8
    for y in range(image.height):
        row = bytearray(width_bytes)
        for x in range(WIDTH):
            if image.getpixel((x, y)) == 0:
                row[x // 8] |= 1 << (7 - x % 8)
        # As the library sends it: the row plus the NUL ctypes appends.
        packed = lzo.compress(bytes(row) + b"\0", 1, False)
        yield (
            BMP
            + (width_bytes ^ KEY16).to_bytes(2, "little")
            + (1 ^ KEY16).to_bytes(2, "little")
            + (len(packed) ^ KEY32).to_bytes(4, "little")
            + bytes(b ^ 13 for b in packed)
        )


def main():
    args = sys.argv[1:]
    preview = "--preview" in args
    args = [a for a in args if a != "--preview"]
    if args:
        text = "\n".join(args)
    elif sys.stdin.isatty():
        sys.exit("usage: echo text | label [--preview]   or   label line [line...]")
    else:
        text = sys.stdin.read()
    image = render(text.strip("\n").expandtabs(4))

    if preview:
        image.save("label.png")
        print(f"label.png: {image.width}x{image.height}")
        return
    data = INITIALIZE + PAPER_WIDTH + b"".join(rows(image)) + FEED
    with socket.socket(socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM) as s:
        s.settimeout(20)
        try:
            s.connect((PRINTER, 1))
        except OSError as e:
            sys.exit(f"label: can't reach the printer at {PRINTER} ({e}); is it on and Bluetooth up?")
        s.sendall(data)
        time.sleep(image.height / ROWS_PER_SECOND + 3)


if __name__ == "__main__":
    main()

"""Cuts assets/branding/app_icon.png into the six pieces the boot animation
moves, written to assets/branding/boot/.

Run from fitness_tracker/ after the icon changes (needs Pillow):

    python3 tool/branding/split_boot_logo.py

Every piece is a full-size canvas with only its own pixels set, so the six
stack back into the logo with no offsets. The two orange pieces keep their
colour; the four dark-grey ones are recoloured light for the dark launch
background. The script prints each piece's centre as an `Alignment`, which
`BootLogo` (lib/app/boot/boot_logo.dart) uses as the pivot it scales from.
"""

from collections import deque
from pathlib import Path

from PIL import Image

SOURCE = Path('assets/branding/app_icon.png')
OUT = Path('assets/branding/boot')
HEIGHT = 600  # px; the logo shows at about 200 dp, 3x on a typical phone
LIGHT = (0xEE, 0xF2, 0xF6)


def main() -> None:
    icon = Image.open(SOURCE).convert('RGBA')
    icon = icon.crop(icon.getchannel('A').getbbox())
    width = round(icon.width * HEIGHT / icon.height)
    icon = icon.resize((width, HEIGHT), Image.LANCZOS)
    px = icon.load()

    def kind(x: int, y: int) -> str | None:
        r, g, _, a = px[x, y]
        if a < 8:
            return None
        return 'orange' if r > g + 60 else 'grey'

    seen: set[tuple[int, int]] = set()
    pieces: list[tuple[str, list[tuple[int, int]]]] = []
    for y in range(HEIGHT):
        for x in range(width):
            k = kind(x, y)
            if k is None or (x, y) in seen:
                continue
            region, queue = [], deque([(x, y)])
            seen.add((x, y))
            while queue:
                cx, cy = queue.popleft()
                region.append((cx, cy))
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        nx, ny = cx + dx, cy + dy
                        if (0 <= nx < width and 0 <= ny < HEIGHT
                                and (nx, ny) not in seen and kind(nx, ny) == k):
                            seen.add((nx, ny))
                            queue.append((nx, ny))
            if len(region) > width * HEIGHT * 0.002:
                pieces.append((k, region))

    named = {}
    for k, region in pieces:
        xs = [p[0] for p in region]
        ys = [p[1] for p in region]
        cx, cy = sum(xs) / len(xs) / width, sum(ys) / len(ys) / HEIGHT
        if k == 'orange':
            name = 'l_upper' if cy < 0.5 else 'l_lower'
        elif cx < 0.35:
            name = 'arm_left'
        elif cy < 0.3:
            name = 'bar_top'
        elif cy > 0.65:
            name = 'block_bottom'
        else:
            name = 'arm_right'
        named[name] = (k, region, (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2)

    expected = {'l_upper', 'l_lower', 'bar_top', 'block_bottom', 'arm_left', 'arm_right'}
    assert set(named) == expected, f'found {sorted(named)}'

    OUT.mkdir(parents=True, exist_ok=True)
    for name, (k, region, bx, by) in sorted(named.items()):
        piece = Image.new('RGBA', (width, HEIGHT), (0, 0, 0, 0))
        out = piece.load()
        for x, y in region:
            r, g, b, a = px[x, y]
            out[x, y] = (r, g, b, a) if k == 'orange' else (*LIGHT, a)
        piece.save(OUT / f'{name}.png', optimize=True)
        print(f'{name}: Alignment({bx / width * 2 - 1:.3f}, {by / HEIGHT * 2 - 1:.3f})')
    print(f'canvas {width}x{HEIGHT}')


if __name__ == '__main__':
    main()

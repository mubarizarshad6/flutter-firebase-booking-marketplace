"""Builds the README images from the end-to-end screenshots.

    cd e2e && npm run screenshots          # docs/screenshots/*.png
    python3 scripts/readme_media.py        # docs/media/banner.png and the two strips

Needs Pillow. The demo GIF is recorded separately (see e2e/demo.spec.ts).
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / 'docs' / 'screenshots'
OUT = ROOT / 'docs' / 'media'
FONTS = ROOT / 'assets' / 'fonts'

EVERGREEN = (30, 91, 79)
EVERGREEN_DARK = (21, 66, 57)
SAGE = (242, 244, 241)
MIST = (221, 235, 230)
INK = (28, 36, 33)
MUTED = (88, 101, 96)


def font(weight: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONTS / f'Figtree_{weight}.ttf'), size)


def phone(name: str, width: int) -> Image.Image:
    """A screenshot with rounded corners and a thin frame, scaled to width."""
    shot = Image.open(SHOTS / f'{name}.png').convert('RGB')
    height = round(shot.height * width / shot.width)
    shot = shot.resize((width, height), Image.LANCZOS)
    radius = round(width * 0.075)
    bezel = max(3, round(width * 0.012))
    framed = Image.new('RGBA', (width + 2 * bezel, height + 2 * bezel), (0, 0, 0, 0))
    ImageDraw.Draw(framed).rounded_rectangle(
        [0, 0, framed.width - 1, framed.height - 1], radius=radius + bezel, fill=(24, 30, 28, 255)
    )
    mask = Image.new('L', (width, height), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, width - 1, height - 1], radius=radius, fill=255)
    framed.paste(shot, (bezel, bezel), mask)
    return framed


def with_shadow(canvas: Image.Image, item: Image.Image, xy: tuple[int, int], blur: int, alpha: int) -> None:
    shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    silhouette = Image.new('RGBA', item.size, (0, 0, 0, alpha))
    shadow.paste(silhouette, (xy[0], xy[1] + blur // 2), item)
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(blur)))
    canvas.alpha_composite(item, xy)


def strip(names: list[tuple[str, str]], path: Path) -> None:
    """Six phones in a row with a short caption under each."""
    width, gap, pad = 360, 48, 64
    phones = [phone(name, width) for name, _ in names]
    caption_font = font('500Medium', 30)
    caption_height = 70
    total_w = pad * 2 + sum(p.width for p in phones) + gap * (len(phones) - 1)
    total_h = pad * 2 + phones[0].height + caption_height
    canvas = Image.new('RGBA', (total_w, total_h), SAGE + (255,))
    draw = ImageDraw.Draw(canvas)
    x = pad
    for item, (_, caption) in zip(phones, names):
        with_shadow(canvas, item, (x, pad), blur=18, alpha=50)
        text_w = draw.textlength(caption, font=caption_font)
        draw.text((x + (item.width - text_w) / 2, pad + item.height + 26), caption, font=caption_font, fill=MUTED)
        x += item.width + gap
    canvas.convert('RGB').save(path, optimize=True)


def banner(path: Path) -> None:
    w, h = 2400, 1000
    canvas = Image.new('RGBA', (w, h), EVERGREEN + (255,))
    draw = ImageDraw.Draw(canvas)
    # A quiet calendar grid behind the phones: the product is about time slots.
    for col in range(13, 25):
        for row in range(0, 9):
            x, y = col * 104 - 40, row * 120 + 20
            draw.rounded_rectangle([x, y, x + 84, y + 96], radius=16, fill=EVERGREEN_DARK + (255,))

    icon = Image.open(ROOT / 'web' / 'icons' / 'Icon-512.png').convert('RGBA').resize((150, 150), Image.LANCZOS)
    canvas.alpha_composite(icon, (150, 250))
    draw.text((150, 430), 'Handy', font=font('700Bold', 150), fill=SAGE)
    draw.text((154, 620), 'Book local pros, pay safely, chat in real time.', font=font('500Medium', 52), fill=MIST)
    draw.text((154, 700), 'Flutter · Firebase · Stripe Connect', font=font('400Regular', 44), fill=(170, 200, 190))

    for name, x, y in (('slot-board', 1300, 190), ('discover', 1640, 110), ('pro-request', 1980, 230)):
        with_shadow(canvas, phone(name, 330), (x, y), blur=28, alpha=110)
    canvas.convert('RGB').save(path, optimize=True)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    banner(OUT / 'banner.png')
    strip(
        [
            ('discover', 'Find a pro'),
            ('pro-profile', 'Choose a service'),
            ('slot-board', 'Pick a time'),
            ('card-hold', 'Hold the card'),
            ('booking-requested', 'Wait for the pro'),
            ('chat', 'Chat'),
        ],
        OUT / 'customer-screens.png',
    )
    strip(
        [
            ('pro-home', 'Pro: new requests'),
            ('pro-request', 'Earnings after fees'),
            ('pro-payouts', 'Stripe payouts'),
            ('bookings', 'Your bookings'),
            ('review', 'Leave a review'),
            ('discover-dark', 'Dark mode'),
        ],
        OUT / 'pro-screens.png',
    )


if __name__ == '__main__':
    main()

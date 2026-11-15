from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

W = 1920
H = 704

TOP_H = 38
HDR_Y = 42
HDR_H = 38
PANE_Y = 84
PANE_W = 944
PANE_H = 531
LEFT_X = 12
RIGHT_X = 964
FOOTER_Y = 626
FOOTER_H = 68

FONT_SANS_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
FONT_MONO_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"


def load_font(path: str, size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    try:
        return ImageFont.truetype(path, size)
    except OSError:
        return ImageFont.load_default()


def load_fonts() -> dict:
    return {
        "sans_13": load_font(FONT_SANS_BOLD, 13),
        "sans_15": load_font(FONT_SANS_BOLD, 15),
        "sans_16": load_font(FONT_SANS_BOLD, 16),
        "sans_18": load_font(FONT_SANS_BOLD, 18),
        "sans_19": load_font(FONT_SANS_BOLD, 19),
        "mono_15": load_font(FONT_MONO_BOLD, 15),
        "mono_19": load_font(FONT_MONO_BOLD, 19),
    }


def load_pane(frame_path: Path | None) -> Image.Image:
    if frame_path and frame_path.is_file():
        with Image.open(frame_path) as im:
            rgb = im.convert("RGB")
            return ImageOps.pad(rgb, (PANE_W, PANE_H), method=Image.Resampling.LANCZOS, color=(17, 24, 39))
    return Image.new("RGB", (PANE_W, PANE_H), (17, 24, 39))


def text_size(draw: ImageDraw.ImageDraw, text: str, font) -> tuple[int, int, int, int]:
    bbox = draw.textbbox((0, 0), text, font=font)
    return bbox[0], bbox[1], bbox[2] - bbox[0], bbox[3] - bbox[1]


def draw_centered_text_y(draw: ImageDraw.ImageDraw, x: int, cy: int, text: str, font, fill) -> int:
    bx0, by0, tw, th = text_size(draw, text, font)
    draw.text((x - bx0, cy - th // 2 - by0), text, font=font, fill=fill)
    return tw


def draw_pill_centered(
    draw: ImageDraw.ImageDraw,
    x: int,
    cy: int,
    text: str,
    font,
    bg,
    fg=(255, 255, 255),
    pad_x: int = 12,
    height: int = 26,
    radius: int = 6,
) -> int:
    bx0, by0, tw, th = text_size(draw, text, font)
    rw = tw + pad_x * 2
    y0 = cy - height // 2
    y1 = y0 + height
    draw.rounded_rectangle((x, y0, x + rw, y1), radius=radius, fill=bg)
    tx = x + (rw - tw) // 2 - bx0
    ty = y0 + (height - th) // 2 - by0
    draw.text((tx, ty), text, font=font, fill=fg)
    return rw


def pill_width(draw: ImageDraw.ImageDraw, text: str, font, pad_x: int = 12) -> int:
    _, _, tw, _ = text_size(draw, text, font)
    return tw + pad_x * 2


def draw_pane_header(
    draw: ImageDraw.ImageDraw,
    hx: int,
    title: str,
    dot_color: tuple[int, int, int],
    passed: int,
    failed: int,
    step_ok: bool | None,
    fonts: dict,
) -> None:
    hx1 = hx + PANE_W - 1
    hy0 = HDR_Y
    hy1 = HDR_Y + HDR_H - 1
    cy = (hy0 + hy1) // 2

    draw.rounded_rectangle((hx, hy0, hx1, hy1), radius=6, fill=(17, 24, 39), outline=(38, 48, 66), width=1)
    draw.ellipse((hx + 14, cy - 4, hx + 22, cy + 4), fill=dot_color)
    draw_centered_text_y(draw, hx + 32, cy, title, fonts["sans_18"], (248, 250, 252))

    # Right side: optional assert pill + tabular counters
    right_cursor = hx1 - 12
    if step_ok is not None:
        p_text = "PASS" if step_ok else "FAIL"
        p_bg = (22, 163, 74) if step_ok else (220, 38, 38)
        pw = pill_width(draw, p_text, fonts["sans_13"], pad_x=10)
        draw_pill_centered(draw, right_cursor - pw, cy, p_text, fonts["sans_13"], bg=p_bg, pad_x=10, height=22, radius=5)
        right_cursor -= pw + 14

    pass_str = f"{passed} pass"
    sep_str = "  ·  "
    fail_str = f"{failed} fail"

    _, _, fw, _ = text_size(draw, fail_str, fonts["mono_15"])
    _, _, sw, _ = text_size(draw, sep_str, fonts["mono_15"])
    _, _, pw2, _ = text_size(draw, pass_str, fonts["mono_15"])

    total_cw = pw2 + sw + fw
    cx = right_cursor - total_cw
    draw_centered_text_y(draw, cx, cy, pass_str, fonts["mono_15"], (134, 239, 172))
    draw_centered_text_y(draw, cx + pw2, cy, sep_str, fonts["mono_15"], (100, 116, 139))
    fail_col = (252, 165, 165) if failed > 0 else (100, 116, 139)
    draw_centered_text_y(draw, cx + pw2 + sw, cy, fail_str, fonts["mono_15"], fail_col)


def format_diag(diag_lines: list[str]) -> str:
    if not diag_lines:
        return ""
    got_val = None
    exp_val = None
    raw = []
    for line in diag_lines:
        low = line.lower()
        if low.startswith("got:"):
            got_val = line[4:].strip()
        elif low.startswith("expected:"):
            exp_val = line[9:].strip()
        else:
            raw.append(line.strip())
    if got_val is not None or exp_val is not None:
        text = f"Sway: {got_val or '?'}   ·   i3 expected: {exp_val or '?'}"
    else:
        text = " ".join(raw)
    if len(text) > 120:
        text = text[:117] + "..."
    return text


def render_frame(
    sway_img: Image.Image,
    i3_img: Image.Image,
    test_name: str,
    step_num: int,
    total_steps: int,
    kind: str,
    label: str,
    sway_ok: bool | None,
    i3_ok: bool | None,
    diag_lines: list[str],
    sway_pass: int,
    sway_fail: int,
    i3_pass: int,
    i3_fail: int,
    fonts: dict,
) -> Image.Image:
    canvas = Image.new("RGB", (W, H), (11, 17, 32))
    draw = ImageDraw.Draw(canvas)

    is_fail = (sway_ok is False)
    is_pass = (kind == "assert" and sway_ok is True)

    # Top metadata strip (y = 0..38)
    top_cy = 18
    draw_centered_text_y(draw, 16, top_cy, test_name, fonts["sans_16"], (241, 245, 249))
    step_str = f"Step {step_num} / {total_steps}"
    bx0, _, stw, _ = text_size(draw, step_str, fonts["mono_15"])
    draw_centered_text_y(draw, W - 16 - stw - bx0, top_cy, step_str, fonts["mono_15"], (148, 163, 184))

    # Progress track (y = 36..38)
    draw.rectangle((0, 36, W - 1, 37), fill=(30, 41, 59))
    prog_w = max(4, int(round(W * (step_num / max(1, total_steps)))))
    prog_col = (239, 68, 68) if is_fail else (59, 130, 246)
    draw.rectangle((0, 36, min(W - 1, prog_w - 1), 37), fill=prog_col)

    # Symmetric pane headers
    sway_dot = (239, 68, 68) if is_fail else ((34, 197, 94) if is_pass else (56, 189, 248))
    draw_pane_header(draw, LEFT_X, "Sway", sway_dot, sway_pass, sway_fail, sway_ok, fonts)
    draw_pane_header(draw, RIGHT_X, "i3", (34, 197, 94), i3_pass, i3_fail, i3_ok, fonts)

    # Outer pane frames (drawn completely outside the screenshot rects!)
    if is_fail:
        draw.rectangle((LEFT_X - 3, PANE_Y - 3, LEFT_X + PANE_W + 2, PANE_Y + PANE_H + 2), outline=(239, 68, 68), width=3)
        if i3_ok is True:
            draw.rectangle((RIGHT_X - 2, PANE_Y - 2, RIGHT_X + PANE_W + 1, PANE_Y + PANE_H + 1), outline=(34, 197, 94), width=2)
        else:
            draw.rectangle((RIGHT_X - 1, PANE_Y - 1, RIGHT_X + PANE_W, PANE_Y + PANE_H), outline=(38, 48, 66), width=1)
    elif is_pass:
        draw.rectangle((LEFT_X - 2, PANE_Y - 2, LEFT_X + PANE_W + 1, PANE_Y + PANE_H + 1), outline=(34, 197, 94), width=2)
        if i3_ok is True:
            draw.rectangle((RIGHT_X - 2, PANE_Y - 2, RIGHT_X + PANE_W + 1, PANE_Y + PANE_H + 1), outline=(34, 197, 94), width=2)
        else:
            draw.rectangle((RIGHT_X - 1, PANE_Y - 1, RIGHT_X + PANE_W, PANE_Y + PANE_H), outline=(38, 48, 66), width=1)
    else:
        draw.rectangle((LEFT_X - 1, PANE_Y - 1, LEFT_X + PANE_W, PANE_Y + PANE_H), outline=(38, 48, 66), width=1)
        draw.rectangle((RIGHT_X - 1, PANE_Y - 1, RIGHT_X + PANE_W, PANE_Y + PANE_H), outline=(38, 48, 66), width=1)

    # Unobstructed panes
    canvas.paste(sway_img, (LEFT_X, PANE_Y))
    canvas.paste(i3_img, (RIGHT_X, PANE_Y))

    # Clean footer bar (y = 626..694)
    if is_fail:
        f_bg = (42, 18, 21)
        f_outline = (153, 27, 27)
        accent = (239, 68, 68)
        badge_text = "FAIL"
        badge_bg = (220, 38, 38)
        label_col = (255, 255, 255)
    elif is_pass:
        f_bg = (13, 38, 30)
        f_outline = (22, 101, 52)
        accent = (34, 197, 94)
        badge_text = "PASS"
        badge_bg = (22, 163, 74)
        label_col = (236, 253, 245)
    elif kind == "cmd":
        f_bg = (17, 24, 39)
        f_outline = (38, 48, 66)
        accent = (56, 189, 248)
        badge_text = "CMD"
        badge_bg = (2, 132, 199)
        label_col = (241, 245, 249)
    else:
        f_bg = (17, 24, 39)
        f_outline = (38, 48, 66)
        accent = (100, 116, 139)
        badge_text = "OPEN"
        badge_bg = (71, 85, 105)
        label_col = (203, 213, 225)

    fx0, fy0, fx1, fy1 = 12, FOOTER_Y, W - 13, FOOTER_Y + FOOTER_H - 1
    f_cy = (fy0 + fy1) // 2
    draw.rounded_rectangle((fx0, fy0, fx1, fy1), radius=8, fill=f_bg, outline=f_outline, width=1)
    draw.rectangle((fx0, fy0 + 6, fx0 + 4, fy1 - 6), fill=accent)

    bw = draw_pill_centered(draw, fx0 + 20, f_cy, badge_text, fonts["sans_15"], bg=badge_bg, pad_x=14, height=30, radius=6)
    text_x = fx0 + 20 + bw + 18

    if len(label) > 94:
        label = label[:91] + "..."
    diag_str = format_diag(diag_lines) if is_fail else ""

    if diag_str:
        draw_centered_text_y(draw, text_x, fy0 + 22, label, fonts["sans_19"], label_col)
        draw_centered_text_y(draw, text_x, fy0 + 48, diag_str, fonts["mono_15"], (252, 165, 165))
    else:
        main_font = fonts["mono_19"] if kind == "cmd" else fonts["sans_19"]
        draw_centered_text_y(draw, text_x, f_cy, label, main_font, label_col)

    return canvas

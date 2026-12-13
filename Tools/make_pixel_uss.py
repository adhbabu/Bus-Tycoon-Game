#!/usr/bin/env python3
"""
Steam (piksel-art) sürümünün arayüz teması: App.uss'ten Pixel.uss üretir.

Arayüz piksel görünümde kök öğeye "pixel" sınıfı alır (UiHost). Pixel.uss, App.uss'in her kuralını ".pixel" ile
önekleyip yeniden yazar (bir sınıf daha belirgin: hep App.uss'in önüne geçer):
  - renkler akşam paletine çevrilir (mavi-yeşil koyu zemin -> mor panel, beyaz yazı -> krem, altın -> piksel altın);
  - köşe yuvarlakları sıfırlanır (keskin piksel köşe);
  - geçişli zemin resimleri (Gradients/card, gold) düz renge döner;
  - kenar kalınlıkları aynen yazılır (aşağıdaki el kuralları temel sınıfları ezer, türevleri yine öne geçer).
Sonuna el yazımı kurallar eklenir: kalın koyu kenar, alt kenarı kalın "basılabilir" kartlar ve düğmeler.

App.uss değişince yeniden çalıştırın: python3 Tools/make_pixel_uss.py
"""
import colorsys
import os
import re

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UI = os.path.join(REPO, "Assets", "_Project", "Resources", "BusTycoon", "UI")
SOURCE = os.path.join(UI, "App.uss")
OUTPUT = os.path.join(UI, "Pixel.uss")

# Kökteki sınıflar (UiHost: bt-root; SetClass: phone, compact, narrow): ".pixel" bunlarla aynı öğede durur
ROOT_CLASSES = {"bt-root", "phone", "compact", "narrow"}

# Akşam paleti (oyun içi örnek görselle aynı)
PAPER, PAPER_HI, PAPER_LO, EDGE = "#3E3858", "#554D74", "#2E2944", "#1E1A2E"
INK, INK_DARK = "#FFF1D6", "#3A2A1E"
GOLD, GOLD_HI, GOLD_LO = "#F4B63E", "#FFE08A", "#C98A2A"

HEX = {
    # yazılar
    "#F1F4F5": INK, "#FFFFFF": "#FFF8EA", "#D3DCDF": "#F0E4EE", "#C7D2D6": "#E8DCEC", "#A9B8BD": "#D6C8E2",
    "#8DA1A8": "#C7B8D8", "#7F949B": "#AE9FC4",
    # vurgular
    "#F5C451": GOLD, "#E5A23A": GOLD_LO, "#F5A524": "#F09A3E", "#1C1708": INK_DARK, "#3DDC84": "#8FD98A",
    "#FF6464": "#FF8E7A", "#FF8A8A": "#FFB0A0", "#5AA9FF": "#8CC4F2",
    # zeminler
    "#0A151B": EDGE, "#0E1A21": PAPER_LO, "#132830": PAPER_LO, "#142229": "#38324F", "#16262D": "#353052",
    "#1A2B32": PAPER, "#1E3640": "#4A4268", "#24414A": PAPER_HI, "#2A4A52": EDGE,
}
RGB = {
    (255, 255, 255): (255, 241, 214),  # beyaz örtüler -> krem
    (241, 244, 245): (255, 241, 214),
    (42, 74, 82): (30, 26, 46),        # kart kenarı -> koyu kenar
    (19, 40, 48): (46, 41, 68),        # sayfa zemini
    (120, 200, 210): (200, 176, 232),
    (245, 196, 81): (244, 182, 62),
    (61, 220, 132): (143, 217, 138),
    (255, 100, 100): (255, 142, 122),
    (90, 169, 255): (140, 196, 242),
    (28, 23, 8): (58, 42, 30),
    (0, 0, 0): (20, 14, 30),
}
GRADIENTS = {"card": PAPER, "gold": GOLD, "goldbutton": GOLD}

COLOR_PROPS = re.compile(r"^(color|background-color|border(-(top|right|bottom|left))?-color|-unity-background-image-tint-color|"
                         r"-unity-text-outline-color|--unity-colors-[\w-]+)$")
RADIUS_PROPS = re.compile(r"^border(-(top|bottom)-(left|right))?-radius$")
WIDTH_PROPS = re.compile(r"^border(-(top|right|bottom|left))?-width$")


def shift(r, g, b):
    """Tabloda olmayan renk: koyu ya da soluk mavi-yeşil tonlar (zemin, soluk yazı) mora döner; canlı vurgular kalır."""
    h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
    if s > 0.04 and 0.42 <= h <= 0.62 and (l < 0.4 or s < 0.3):
        h = 0.71
        s = min(1.0, s * 0.8)
    rr, gg, bb = colorsys.hls_to_rgb(h, l, s)
    return round(rr * 255), round(gg * 255), round(bb * 255)


def map_color(match):
    text = match.group(0)
    if text.startswith("#"):
        key = text.upper()
        if len(key) == 4:
            key = "#" + "".join(c * 2 for c in key[1:])
        if key in HEX:
            return HEX[key]
        r, g, b = shift(int(key[1:3], 16), int(key[3:5], 16), int(key[5:7], 16))
        return f"#{r:02X}{g:02X}{b:02X}"
    parts = [p.strip() for p in text[text.index("(") + 1:-1].split(",")]
    rgb = tuple(int(float(p)) for p in parts[:3])
    rgb = RGB.get(rgb) or shift(*rgb)
    alpha = parts[3] if len(parts) > 3 else "1"
    return f"rgba({rgb[0]}, {rgb[1]}, {rgb[2]}, {alpha})"


def recolor(value):
    return re.sub(r"#[0-9A-Fa-f]{6}\b|#[0-9A-Fa-f]{3}\b|rgba?\([^)]*\)", map_color, value)


def prefix(selector):
    """".pixel" önekli seçici: ilk parça kökteki bir sınıfı içeriyorsa ".pixel" aynı parçaya eklenir."""
    selector = selector.strip()
    first = re.match(r"[^\s>]+", selector).group(0)
    classes = set(re.findall(r"\.([\w-]+)", first))
    if classes & ROOT_CLASSES:
        return ".pixel" + selector if not first.startswith(".") else selector.replace(first, first + ".pixel", 1)
    return ".pixel " + selector


def convert(css):
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
    out = []
    for match in re.finditer(r"([^{}]+)\{([^}]*)\}", css):
        selectors, body = match.group(1).strip(), match.group(2)
        if selectors.startswith("@"):
            continue
        props = []
        declared = {}
        for decl in body.split(";"):
            if ":" not in decl:
                continue
            name, value = (s.strip() for s in decl.split(":", 1))
            declared[name] = value
        for name, value in declared.items():
            if COLOR_PROPS.match(name):
                props.append((name, recolor(value)))
            elif RADIUS_PROPS.match(name):
                props.append((name, "0"))
            elif WIDTH_PROPS.match(name):
                props.append((name, value))
            elif name == "background-image":
                gradient = re.search(r'Gradients/(\w+)', value)
                if gradient:
                    props.append(("background-image", "none"))
                    if "background-color" not in declared:
                        props.append(("background-color", GRADIENTS.get(gradient.group(1), PAPER)))
        if not props:
            continue
        joined = ",\n".join(prefix(s) for s in selectors.split(","))
        out.append(joined + " {\n" + "".join(f"    {n}: {v};\n" for n, v in props) + "}\n")
    return out


# El yazımı kurallar: temel sınıflara kalın koyu kenar ve "basılabilir" alt kenar. Türevler (ör. .is-page) yukarıdaki
# üretilmiş kurallarla daha belirgin kaldığından kendi kenar ayarlarını korur; korunmaması gerekenler burada yazılı.
HAND = f"""
/* ------------------------------------------------------------------ el yazımı: piksel çerçeveler */

.pixel .bt-card,
.pixel .bt-sheet {{
    background-color: {PAPER};
    border-width: 2px;
    border-bottom-width: 4px;
    border-color: {EDGE};
}}

.pixel .bt-sheet.is-page {{
    border-width: 0;
    background-color: {PAPER_LO};
}}

.pixel .is-page .bt-item {{
    background-color: {PAPER};
    border-width: 2px;
    border-bottom-width: 4px;
    border-color: {EDGE};
}}

.pixel .bt-item {{
    border-width: 2px;
    border-color: rgba(30, 26, 46, 0.55);
}}

.pixel .bt-item.is-current {{
    border-color: {GOLD};
}}

.pixel .bt-topbar {{
    background-color: {PAPER_LO};
    border-bottom-width: 3px;
    border-color: {EDGE};
}}

.pixel .bt-tabs {{
    background-color: {PAPER_LO};
    border-top-width: 3px;
    border-color: {EDGE};
}}

.pixel .bt-tab-item.is-active {{
    background-color: {PAPER_HI};
    border-width: 2px;
    border-bottom-width: 4px;
    border-color: {EDGE};
}}

.pixel .bt-btn {{
    background-color: {PAPER_HI};
    border-width: 2px;
    border-bottom-width: 4px;
    border-color: {EDGE};
}}

.pixel .bt-btn:hover {{
    background-color: #615884;
}}

.pixel .bt-btn:active {{
    border-top-width: 4px;
    border-bottom-width: 2px;
}}

.pixel .bt-btn.is-primary {{
    background-color: {GOLD};
    border-color: {EDGE};
    color: {INK_DARK};
}}

.pixel .bt-btn.is-primary:hover {{
    background-color: {GOLD_HI};
}}

.pixel .bt-btn.is-danger {{
    border-color: {EDGE};
}}

.pixel .bt-mapbutton__disc {{
    background-color: {GOLD};
    border-width: 3px;
    border-bottom-width: 6px;
    border-color: {EDGE};
}}

.pixel .bt-toast {{
    background-color: {PAPER};
    border-width: 2px;
    border-bottom-width: 4px;
    border-left-width: 8px;
    border-color: {EDGE};
}}

.pixel .bt-modal {{
    background-color: {PAPER};
    border-width: 3px;
    border-bottom-width: 6px;
    border-color: {EDGE};
}}

.pixel .bt-pill,
.pixel .bt-chip {{
    border-width: 2px;
    border-color: rgba(30, 26, 46, 0.6);
}}

.pixel .bt-bar {{
    height: 6px;
    background-color: {EDGE};
}}
"""

HEADER = """/*
 * ÜRETİLMİŞ DOSYA — elle değiştirmeyin: python3 Tools/make_pixel_uss.py (kaynak: App.uss + aracın içindeki el kuralları).
 * Piksel-art (Steam) arayüz teması: kökte "pixel" sınıfı varken App.uss'in renklerini, köşelerini ve zeminlerini ezer.
 * Palet: panel #3E3858 · açık #554D74 · koyu #2E2944 · kenar #1E1A2E · yazı #FFF1D6 · altın #F4B63E.
 */

"""


def main():
    with open(SOURCE, encoding="utf-8") as f:
        rules = convert(f.read())
    with open(OUTPUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(HEADER)
        f.write("\n".join(rules))
        f.write(HAND)
    print(f"Pixel.uss: {len(rules)} kural, {os.path.getsize(OUTPUT) // 1024} KB")


if __name__ == "__main__":
    main()

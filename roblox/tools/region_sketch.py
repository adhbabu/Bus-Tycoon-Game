#!/usr/bin/env python3
"""Bölge seçim kartının küçük haritası için özet (src/shared/RegionSketch.luau).

Her bölgenin dünya haritasındaki sınırları (RegionData/<Bölge>/Meta.luau minX..maxZ, stud), şehir sayısı ve en
kalabalık DOTS şehrinin konumu (tam sayıya yuvarlanmış). Şehirlerin olduğu sunucularda bölge verisi yoktur; seçim
kartı (Ui/RegionMap) bu küçük özetle bölgenin dünyadaki yerini çizer. tests/run.luau özetin bölge verisiyle uyduğunu
denetler. Kullanım: python3 tools/region_sketch.py  (roblox/ klasöründen)
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATA = ROOT / "src" / "server" / "RegionData"
OUT = ROOT / "src" / "shared" / "RegionSketch.luau"
DOTS = 12
REGIONS = [("europe", "Europe"), ("eastern_europe", "EasternEurope"), ("china", "China"), ("japan", "Japan"),
           ("america", "America")]


def field(text, name):
    match = re.search(rf"^\s*{name} = (-?[0-9.]+),", text, re.M)
    assert match, name
    return float(match.group(1))


def main():
    lines = [
        "--!strict",
        "-- Bölgelerin küçük özeti (tools/region_sketch.py üretir; elle düzenlemeyin): dünya haritasındaki sınırlar (stud),",
        "-- şehir sayısı ve en kalabalık şehirlerin konumu (x, z, x, z, …). Bölge seçim kartı ve rebirth paneli",
        "-- (Ui/RegionMap) bununla bölgenin dünyadaki yerini çizer; şehir sunucularında bölge verisi yoktur.",
        "",
        "export type Sketch = { minX: number, minZ: number, maxX: number, maxZ: number, cities: number, dots: { number } }",
        "",
        "local SKETCH: { [string]: Sketch } = {",
    ]
    for region_id, folder in REGIONS:
        text = (DATA / folder / "Meta.luau").read_text(encoding="utf-8")
        cities = [(float(p), float(x), float(z)) for x, z, p in
                  re.findall(r"x = (-?[0-9.]+), z = (-?[0-9.]+), pop = ([0-9.]+)", text)]
        top = sorted(cities, key=lambda c: -c[0])[:DOTS]
        dots = ", ".join(f"{round(x)}, {round(z)}" for _, x, z in top)
        box = ", ".join(f"{k} = {int(field(text, k))}" for k in ("minX", "minZ", "maxX", "maxZ"))
        lines.append(f"\t{region_id} = table.freeze({{ {box}, cities = {len(cities)}, dots = table.freeze({{ {dots} }}) }}),")
    lines += ["}", "", "return table.freeze(SKETCH)", ""]
    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"{OUT.relative_to(ROOT)} yazıldı")


if __name__ == "__main__":
    main()

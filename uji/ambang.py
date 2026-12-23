"""Sebaran redaman gema (mic asli dikurangi mic bersih, dB) dan keyakinan kata, untuk memilih nilai di `Ambang`.
Pakai: ambang.py <folder>... (mode default, setelah notulis process --simpan-rincian)"""
import json, math, sys
from nilai import kata
def tingkat(r, a, b):
    x = r[max(0, int(a / .02)):max(int(a / .02) + 1, math.ceil(b / .02))]
    return 20 * math.log10(math.sqrt(sum(v * v for v in x) / max(1, len(x))) + 1e-9)
pemakai, gema, yakin = [], [], []
for f in sys.argv[1:]:
    d = json.load(open(f + "/rincian.json")); K = json.load(open(f + "/kunci.json"))
    for t in ("sistem", "mic"):
        for k in d[t]["kata"]:
            dekat = lambda s: any(u["mulai"] - .7 < k["mulai"] < u["akhir"] + .7 and set(kata(k["teks"])) & set(kata(u["teks"])) for u in K if u["track"] == s)
            yakin.append((k["yakin"], dekat(t)))
            if t == "mic":
                red = tingkat(d["asli"], k["mulai"], k["akhir"]) - tingkat(d["bersih"], k["mulai"], k["akhir"])
                if dekat("mic"): pemakai.append(red)
                elif dekat("sistem"): gema.append(red)
for nama, x in (("kata pemakai", pemakai), ("sisa gema", gema)):
    x.sort(); print(nama, len(x), "persentil 5/50/95/100:", [round(x[min(len(x) - 1, int(len(x) * p))], 1) for p in (.05, .5, .95, 1)] if x else "-")
for a in (6, 8, 10, 12, 15, 20): print(f"redaman >= {a} dB: {sum(v >= a for v in gema)}/{len(gema)} sisa gema, {sum(v >= a for v in pemakai)}/{len(pemakai)} kata pemakai")
for a in (.3, .4, .5, .6, .7, .8): print(f"yakin < {a}: {sum(y < a and not b for y, b in yakin)}/{sum(not b for _, b in yakin)} salah, {sum(y < a and b for y, b in yakin)}/{sum(b for _, b in yakin)} benar")

"""Menilai hasil simulasi terhadap kunci jawaban. Pakai: nilai.py <folder>... (setelah notulis process --simpan-rincian)"""
import collections, json, pathlib, re, sys

def kata(s): return re.sub(r"[^\w\s]", " ", s.lower().replace("-", " ")).split()

def sejajar(r, h):
    """Daftar (indeks acuan | None, indeks hipotesis | None, sama) dari penyejajaran Levenshtein."""
    d = [list(range(len(h) + 1))]
    for i, a in enumerate(r, 1):
        b = [i]; l = d[-1]
        for j, c in enumerate(h, 1): b.append(min(l[j] + 1, b[-1] + 1, l[j-1] + (a != c)))
        d.append(b)
    i, j, o = len(r), len(h), []
    while i or j:
        if i and j and d[i][j] == d[i-1][j-1] + (r[i-1] != h[j-1]): i -= 1; j -= 1; o.append((i, j, r[i] == h[j]))
        elif i and d[i][j] == d[i-1][j] + 1: i -= 1; o.append((i, None, False))
        else: j -= 1; o.append((None, j, False))
    return o[::-1]

def nilai(f, contoh=False):
    f = pathlib.Path(f); kunci = json.load(open(f / "kunci.json")); seg = json.load(open(f / "segmen.json"))
    hip = {"sistem": [], "mic": []}; kosong = 0
    for s in seg:
        if "sumber" not in s: kosong += 1; continue
        for k in s["kata"]:
            if k["teks"].startswith("["): kosong += 1; continue   # penanda program, bukan hasil transkripsi
            for w in kata(k["teks"]): hip[s["sumber"]].append((k["mulai"], k["akhir"], w, k["ragu"], (s["sumber"], s["nomor"]), s["label"]))
    h = {"folder": f.name}
    peta = collections.defaultdict(collections.Counter)
    for t in ["sistem", "mic"]:
        H = sorted(hip[t]); U = [u for u in kunci if u["track"] == t]; lain = [u for u in kunci if u["track"] != t]
        R = [(w, n) for n, u in enumerate(U) for w in kata(u["teks"])]
        o = sejajar([w for w, _ in R], [x[2] for x in H])
        S = sum(1 for i, j, ok in o if i is not None and j is not None and not ok); D = sum(j is None for _, j, _ in o); I = sum(i is None for i, _, _ in o)
        h[t] = dict(kata=len(R), WER=round((S + D + I) / len(R) * 100, 1), ganti=S, hilang=D, tambah=I)
        # Ucapan bertumpuk dinilai terpisah: di situlah kata paling mudah hilang.
        tumpuk = [any(v["mulai"] < u["akhir"] and v["akhir"] > u["mulai"] for v in kunci if v is not u) for u in U]
        for nama, mau in [("sendiri", False), ("bertumpuk", True)]:
            n = sum(tumpuk[R[i][1]] == mau for i in range(len(R))); b = sum(ok and tumpuk[R[i][1]] == mau for i, _, ok in o if i is not None)
            h[t]["benar_" + nama] = f"{b}/{n}"
        hilang_utuh = [u["teks"] for n, u in enumerate(U) if not any(ok and R[i][1] == n for i, _, ok in o if i is not None)]
        h[t]["ucapan_hilang_utuh"] = len(hilang_utuh)
        # Kegagalan terburuk: sebagian besar ucapan hilang dan transkrip tidak memberi tanda apa pun di waktu itu.
        benar = collections.Counter(R[i][1] for i, _, ok in o if ok and i is not None)
        buruk = [u for n, u in enumerate(U) if benar[n] < len(kata(u["teks"])) / 2]
        tanda = [(k["mulai"], k["akhir"]) for s in seg for k in s["kata"] if k["teks"].startswith("[")]
        diam = [u for u in buruk if not any(min(b, u["akhir"]) - max(a, u["mulai"]) > .3 for a, b in tanda)]
        h[t]["hilang_lebih_separuh"] = len(buruk); h[t]["di_antaranya_tanpa_tanda"] = len(diam)
        if contoh: print(t, "HILANG TANPA TANDA:", [(round(u["mulai"], 1), u["orang"], u["teks"]) for u in diam])
        salah = [(H[j], i) for i, j, ok in o if j is not None and not ok]
        h[t]["salah_ditandai"] = f"{sum(x[3] for x, _ in salah)}/{len(salah)}"; h[t]["benar_ditandai"] = f"{sum(H[j][3] for _, j, ok in o if ok)}/{sum(ok for *_, ok in o)}"
        h[t]["kata_saat_hening"] = sum(not any(u["mulai"] - 1 < x[1] and x[0] < u["akhir"] + 1 for u in kunci) for x in H)
        if t == "mic":
            lebih = [x for x, i in salah if i is None or True]
            h["duplikat_peserta"] = sum(any(u["mulai"] - .7 < x[0] < u["akhir"] + .7 and x[2] in kata(u["teks"]) for u in lain) and not any(u["mulai"] - .7 < x[0] < u["akhir"] + .7 and x[2] in kata(u["teks"]) for u in U) for x in lebih)
        for i, j, ok in o:
            if ok: peta[H[j][4]][U[R[i][1]]["orang"]] += 1; peta[("L", H[j][5])][U[R[i][1]]["orang"]] += 1
        if contoh:
            print(t, "ucapan hilang utuh:", hilang_utuh[:8]); print(t, "kata salah:", [(R[i][0] if i is not None else "-", H[j][2] if j is not None else "-") for i, j, ok in o if not ok][:40])
    g = {k: v for k, v in peta.items() if k[0] != "L"}
    h["pembicara_benar"] = f"{sum(v.most_common(1)[0][1] for v in g.values())}/{sum(sum(v.values()) for v in g.values())}"; h["klaster"] = len(g)
    h["label"] = {k[1]: dict(v) for k, v in peta.items() if k[0] == "L"}; h["keterangan_program"] = kosong
    print(json.dumps(h, ensure_ascii=False, indent=1))
if __name__ == "__main__":
    c = "--contoh" in sys.argv
    for f in sys.argv[1:]:
        if f != "--contoh": nilai(f, c)

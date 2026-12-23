"""WER pada FLEURS Indonesia (CC-BY-4.0). Pakai: wer.py <notulis> <folder_fleurs> [jumlah=100]"""
import csv, json, pathlib, random, subprocess, sys, tempfile
from nilai import kata, sejajar
n, d = sys.argv[1], pathlib.Path(sys.argv[2]); m = int(sys.argv[3]) if len(sys.argv) > 3 else 100
b = [r for r in csv.reader(open(d / "test.tsv"), delimiter="\t", quoting=csv.QUOTE_NONE) if (d / "test" / r[1]).exists()]
# Kalimat berangka dilewati: "dua puluh" dan "20" sama-sama benar, tetapi dihitung salah.
b = [r for r in b if not any(c.isdigit() for c in r[2])]; random.Random(1).shuffle(b); b = b[:m]
acuan = {str(d / "test" / r[1]): r[2] for r in b}
with tempfile.NamedTemporaryFile("w", suffix=".txt") as f:
    f.write("\n".join(acuan)); f.flush(); o = subprocess.run([n, "uji-transkripsi", f.name], capture_output=True, text=True, check=True).stdout
S = D = I = N = 0; audio = proses = 0.0; ragu = []
for l in o.splitlines():
    if not l.startswith("HASIL\t"): continue
    _, f, a, p, j = l.split("\t", 4); r = kata(acuan[f]); K = [(w, k["yakin"]) for k in json.loads(j) for w in kata(k["teks"])]; h = [w for w, _ in K]
    s = sejajar(r, h); N += len(r); audio += float(a); proses += float(p)
    S += sum(i is not None and k is not None and not ok for i, k, ok in s); D += sum(k is None for _, k, _ in s); I += sum(i is None for i, _, _ in s)
    ragu += [(K[k][1], ok) for _, k, ok in s if k is not None]
print(f"{len(b)} kalimat, {N} kata: WER {(S+D+I)/N*100:.1f}% (ganti {S}, hilang {D}, tambah {I}); audio {audio:.0f} dtk, proses {proses:.0f} dtk")
for t in (.3, .4, .5, .6, .7, .8):
    x = [ok for y, ok in ragu if y < t]; print(f"ambang {t}: {sum(not k for k in x)}/{sum(not k for _, k in ragu)} kata salah ditandai, {sum(x)}/{sum(k for _, k in ragu)} kata benar ikut ditandai")

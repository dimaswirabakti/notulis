"""Membuat meeting simulasi dua track beserta kunci jawabannya, dalam format rekaman Notulis.

Suara: Common Voice Indonesia (CC0) dan suara sintetis macOS untuk perkenalan diri dan istilah Inggris.
Pakai: simulasi.py <folder_cv> <folder_keluar> [--menit 10] [--gema-db 0] [--tanpa-gema] [--drift-ppm 0]
       [--rir rir.npy] [--hening 60] [--benih 1]
"""
import argparse, csv, json, pathlib, struct, subprocess, tempfile
import numpy as np
L = 48000

def muat(p):
    b = subprocess.run(["ffmpeg", "-v", "error", "-i", str(p), "-ac", "1", "-ar", str(L), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(b, "<f4").copy()
    e = np.convolve(np.abs(x), np.ones(960) / 960, "same"); k = np.where(e > e.max() * .04)[0]   # buang hening di tepi
    x = x[max(0, k[0] - 2400):k[-1] + 2400]
    return x / (np.sqrt(np.mean(x[np.abs(x) > np.abs(x).max() * .05] ** 2)) + 1e-9) * .1            # sekitar -20 dBFS

def ucapkan(teks, nada, tmp):
    f = tmp / f"{abs(hash((teks, nada)))}.aiff"
    subprocess.run(["say", "-v", "Damayanti", "-o", str(f), teks], check=True)                       # ke file, bukan speaker
    if nada != 1:
        g = f.with_suffix(".wav")
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(f), "-af", f"aresample={L},asetrate={int(L*nada)},atempo={1/nada:.4f},aresample={L}", str(g)], check=True); f = g
    return muat(f)

def konvolusi(x, h):
    n = 1 << 18; m = n - len(h) + 1; H = np.fft.rfft(h, n); y = np.zeros(len(x) + n, np.float32)
    for i in range(0, len(x), m):
        b = np.fft.irfft(np.fft.rfft(x[i:i+m], n) * H, n); y[i:i+n] += b
    return y[:len(x)]

SINTETIS = {
  "Damayanti": (1.0, "sistem", ["Halo semua, nama saya Damayanti, dari tim data.", "Kita review dulu progress sprint minggu lalu.", "Deadline untuk launching produk tetap akhir bulan.",
     "Tolong update dashboard sebelum meeting berikutnya.", "Budget marketing naik lima belas persen.", "Saya setuju dengan usulan tadi.", "Feedback dari client sudah saya kirim lewat email."]),
  "Budi": (0.78, "mic", ["Perkenalkan, saya Budi, project manager di sini.", "Menurut saya timeline ini terlalu ketat.", "Kita perlu testing tambahan sebelum release.",
     "Saya akan follow up ke tim backend besok pagi.", "Risikonya ada di integrasi payment gateway.", "Baik, action item itu saya yang pegang."]),
}

def main():
    p = argparse.ArgumentParser(); a = p.add_argument
    a("cv"); a("keluar"); a("--menit", type=float, default=10); a("--gema-db", type=float, default=0); a("--tanpa-gema", action="store_true")
    a("--drift-ppm", type=float, default=0); a("--rir"); a("--hening", type=float, default=60); a("--benih", type=int, default=1); a("--mic-db", type=float, default=-6)
    o = p.parse_args(); rng = np.random.default_rng(o.benih); cv = pathlib.Path(o.cv); tmp = pathlib.Path(tempfile.mkdtemp())
    ada = {f.name for f in (cv / "id_test_0").iterdir()}; orang = {}
    for r in csv.DictReader(open(cv / "test.tsv"), delimiter="\t", quoting=csv.QUOTE_NONE):
        if r["path"] in ada and len(r["sentence"].split()) >= 4: orang.setdefault(r["client_id"], []).append(r)
    banyak = sorted(orang.values(), key=len, reverse=True)
    antre = {}
    for nama, k in zip(["cv_A", "cv_B", "cv_M"], range(3)):
        s = [banyak[k][i] for i in rng.permutation(len(banyak[k]))]; antre[nama] = [("cv", r["path"], r["sentence"]) for r in s]
    for nama, (nada, _, k) in SINTETIS.items(): antre[nama] = [("say", nada, t) for t in k]
    track = {"cv_A": "sistem", "cv_B": "sistem", "cv_M": "mic", "Damayanti": "sistem", "Budi": "mic"}
    n = int(o.menit * 60 * L); sis = np.zeros(n + 60 * L, np.float32); mic = np.zeros(n + 60 * L, np.float32); kunci = []; t = 1.0
    hening_di = [o.menit * 60 * .4]; pos = {k: 0 for k in antre}; urutan = ["Damayanti", "cv_A", "Budi", "cv_B", "cv_M"]; i = 0
    while t < o.menit * 60 - 12:
        nama = urutan[i] if i < len(urutan) else str(rng.choice(list(antre), p=[.24, .22, .24, .15, .15])); i += 1
        if kunci and nama == kunci[-1]["orang"]: t = max(t, kunci[-1]["akhir"] + .3)          # orang tidak menimpa dirinya sendiri
        jenis, x, teks = antre[nama][pos[nama] % len(antre[nama])]; pos[nama] += 1
        y = muat(cv / "id_test_0" / x) if jenis == "cv" else ucapkan(teks, x, tmp)
        s = int(t * L); (sis if track[nama] == "sistem" else mic)[s:s+len(y)] += y if track[nama] == "sistem" else y * 10 ** (o.mic_db / 20)
        kunci.append(dict(track=track[nama], orang=nama, mulai=t, akhir=t + len(y) / L, teks=teks)); t += len(y) / L
        if hening_di and t > hening_di[0]: hening_di.pop(0); t += o.hening
        else: t += -min(2.0, len(y) / L * .6) if i > 5 and rng.random() < .3 else rng.uniform(.25, 1.4)   # 30% giliran bertumpuk
    sis, mic = sis[:n], mic[:n]
    if not o.tanpa_gema:
        if o.rir: h = np.load(o.rir)
        else:
            m = int(.25 * L); h = np.zeros(int(.042 * L) + m); h[-m:] = rng.standard_normal(m) * np.exp(-np.arange(m) / L * 6.9 / .3) * .02; h[int(.042 * L)] = .4
        speaker = np.tanh(sis * 2.5) / 2.5                                                          # speaker laptop tidak linear
        mic = mic + konvolusi(speaker, h) * 10 ** (o.gema_db / 20)
    if o.drift_ppm: k = np.arange(n); mic = np.interp(k * (1 - o.drift_ppm * 1e-6), k, mic).astype(np.float32)
    m = min(n, 60 * L); w = np.fft.rfft(rng.standard_normal(m)); f = np.fft.rfftfreq(m, 1 / L); d = np.fft.irfft(w / np.sqrt(np.maximum(f, 50)), m)
    mic = mic + np.resize(d / d.std() * 10 ** (-62 / 20), n).astype(np.float32)                     # derau ruangan
    k = pathlib.Path(o.keluar); k.mkdir(parents=True, exist_ok=True)
    x = np.clip(np.stack([sis, mic], 1) * 32767, -32768, 32767).round().astype("<i2")
    kepala = b"caff" + struct.pack(">HH", 1, 0) + b"desc" + struct.pack(">qd4sIIIII", 32, L, b"lpcm", 2, 4, 1, 2, 16) + b"data" + struct.pack(">qI", -1, 0)
    (k / "rekaman.caf").write_bytes(kepala + x.tobytes())
    json.dump(dict(mulai="2026-12-23T07:00:00Z", mode="earphone" if o.tanpa_gema else "speaker", hilang=[], kejadian=[], selesaiNormal=True), open(k / "rekaman.json", "w"))
    json.dump(kunci, open(k / "kunci.json", "w"), ensure_ascii=False, indent=1)
    print(f"{k}: {n/L/60:.1f} menit, {len(kunci)} ucapan, {sum(len(u['teks'].split()) for u in kunci)} kata")
if __name__ == "__main__": main()

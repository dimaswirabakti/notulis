"""Membuat rekaman yang terputus dari rekaman simulasi: file berhenti di tengah frame dan ada bagian yang tidak terekam.
Pakai: pulih.py <folder_simulasi> <folder_keluar> [--detik 100] [--tanpa-catatan]"""
import argparse, json, pathlib
p = argparse.ArgumentParser(); p.add_argument("dari"); p.add_argument("ke"); p.add_argument("--detik", type=int, default=100); p.add_argument("--tanpa-catatan", action="store_true")
o = p.parse_args(); a, b = pathlib.Path(o.dari), pathlib.Path(o.ke); b.mkdir(parents=True)
x = bytearray(open(a / "rekaman.caf", "rb").read(68 + o.detik * 48000 * 4 + 3))              # +3 byte: penulisan terpotong di tengah frame
x[68 + 40 * 192000:68 + 46 * 192000] = bytes(6 * 192000)                                      # 6 detik terputus, diisi hening oleh perekam
(b / "rekaman.caf").write_bytes(x)
if o.tanpa_catatan: (b / "rekaman.json").write_text('{"mulai": "2026-')                       # catatan rusak
else:
    c = json.load(open(a / "rekaman.json")); c.update(selesaiNormal=False, hilang=[dict(detik=40, durasi=6, alasan="mic berganti")], kejadian=[]); json.dump(c, open(b / "rekaman.json", "w"))

# Notulis

Perekam dan pentranskrip meeting lokal untuk MacBook Apple Silicon, dijalankan dari Terminal.

## Dokumen

- `docs/superpowers/specs/2026-12-23-notulis-design.md`: sumber kebenaran untuk perilaku, output, dan batasan.
- `docs/PROGRESS.md`: status, hasil tes, masalah, dan keputusan.
- `CHANGELOG.md`: perubahan per versi.

**Baca `docs/PROGRESS.md` di awal sesi. Perbarui setiap kali satu pekerjaan selesai, di commit yang sama dengan kodenya.** Bedakan selalu: sudah diuji, baru diuji dengan simulasi, atau masih asumsi.

## Aturan

- Dua kegagalan terburuk: ucapan hilang tanpa tanda, dan teks salah yang meyakinkan. Kalau ragu, pertahankan teks dan beri `(?)`.
- Semua proses lokal. Jaringan hanya dipakai `notulis setup` dan skrip pemasangan.
- Jangan pernah menghapus `rekaman.caf` secara otomatis.
- Repo ini public. Rekaman, transkrip, dataset, dan model disimpan di luar repo (`~/notulis-tes/`).
- Jangan menyebut sesuatu berfungsi kalau belum dijalankan.
- Ambang di `Ambang` (`Dasar.swift`) dipilih dari hasil tes. Kalau diubah, catat angkanya di PROGRESS.
- Periksa lisensi setiap library dan model baru.
- `git push` hanya dengan persetujuan pemilik. Commit tanpa atribusi AI.

## Perintah

```
swift build -c release          # program di .build/release/notulis
./scripts/tes.sh                # tes; bisa tanpa Xcode
./scripts/pasang-localvqe.sh    # membangun penghapus gema
```

Uji simulasi (butuh Python dengan numpy, ffmpeg, dan dataset; lihat komentar di tiap file): `uji/simulasi.py`, lalu `notulis process <folder> --simpan-rincian`, lalu `uji/nilai.py`. `--pakai-rincian` mengulang perakitan tanpa transkripsi ulang. `uji/wer.py` mengukur WER.

`NOTULIS_UJI_TANPA_MIC=1` menguji rekaman tanpa membuka mic, `NOTULIS_FOLDER` mengganti `~/Meetings`.

## Struktur

- `Sources/NotulisInti`: logika murni tanpa perangkat atau model, dan semua tesnya. Format rekaman, sesi rekam (sambung ulang, peringatan), pemotong audio, duplikat, karangan, pembicara, nama, penulisan transkrip.
- `Sources/notulis`: perintah, Core Audio (`Penangkap`), nada pemeriksa (`Nada`), LocalVQE (`Gema`), Whisper dan SpeakerKit (`Pemroses`, `Model`).
- `uji/`: pembuat meeting simulasi dan penilai.

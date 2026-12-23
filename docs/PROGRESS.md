# Perkembangan Notulis

Terakhir diperbarui: 2026-12-23. Perilaku yang dituju ada di [dokumen desain](superpowers/specs/2026-12-23-notulis-design.md).

Tanda: **[nyata]** diuji di perangkat asli, **[simulasi]** hanya diuji dengan data buatan, **[asumsi]** belum diuji.

## Status

MVP sedang diuji dengan meeting simulasi. Belum pernah dipakai di meeting sungguhan.

## Selesai

- Tahap 1: Argmax SDK, LocalVQE, dan tes Swift bisa dibangun tanpa Xcode. **[nyata]**
- Prototipe perekam: dua track bersuara, 48 detik tanpa lompatan, mic tertinggal 42,4 ms dari audio sistem di awal dan akhir, file dari `kill -9` tetap terbaca, tap mati ditolak saat mulai. **[nyata]**
- Nada pemeriksa 1 kHz pada -100 dBFS terbaca tap di volume 100, 0, dan mute, dan tidak bisa dibedakan dari derau ruangan oleh mic. **[nyata]**
- Perekam produk: sambungan Core Audio, Ctrl+C, dan `kill -9`, tanpa membuka mic. **[nyata, 8 detik]**
- Sambung ulang saat perangkat berganti, peringatan sunyi, dan pengisian bagian hilang. **[simulasi]**
- Pemrosesan lengkap di mode default dan `--earphone`. **[simulasi]**

## Keputusan

| Tanggal | Keputusan | Alasan |
|---|---|---|
| 2026-12-23 | Tes manual dibatalkan | Keputusan pemilik; risikonya diterima. Diganti data publik dan simulasi. |
| 2026-12-23 | Whisper large-v3, bahasa `id`; Qwen3-ASR dilewati | Keputusan pemilik. |
| 2026-12-23 | Rekaman lossless tidak pernah dihapus otomatis | Keputusan pemilik. |
| 2026-12-23 | Pemotong audio sendiri, bukan bawaan WhisperKit 1.2.0 | Bawaannya bisa melewatkan sampai 1 detik terakhir dan hanya mencatat potongan gagal di log. |
| 2026-12-23 | Karangan dibuang hanya kalau tidak ada pembicara dan audionya hening | "Terima kasih" karangan punya keyakinan sampai 1,0, jadi ambang keyakinan tidak cukup. |
| 2026-12-23 | Bagian berisi ucapan tanpa kata ditranskrip ulang sendirian | Whisper pernah melewati satu ucapan 5 detik di tengah potongan panjang. |

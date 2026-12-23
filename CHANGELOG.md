# Changelog

Format mengikuti [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) dan versi mengikuti [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Laporan kesehatan rekaman disimpan sebagai `kesehatan.txt` di folder meeting.
- Opsi `--peserta` untuk jumlah orang lain di meeting, tombol `+` dan `-` untuk mengubahnya saat merekam, dan `process --peserta` untuk memperbaikinya sesudahnya.

### Changed

- Bagian sunyi yang lebih dari lima diringkas di laporan kesehatan: jumlah, total, dan yang terpanjang.

### Fixed

- Headset yang memotong hening tidak lagi diperingatkan setiap kali pemakai diam 5 detik. Peringatannya muncul setelah 30 detik.

## [0.1.0] - 2026-12-23

Versi pertama. Diuji dengan data publik dan meeting simulasi, belum dengan meeting sungguhan.

### Added

- `notulis start` merekam audio sistem dan mic sebagai dua track lossless, lalu membuat transkrip setelah Ctrl+C.
- `notulis start --earphone` untuk meeting yang suaranya hanya terdengar di earphone.
- `notulis process <folder>` untuk memproses ulang rekaman, dengan pilihan mengganti mode.
- `notulis setup` untuk mengunduh model satu kali.
- Penghapusan gema dari track mic dengan LocalVQE v1.4-AEC.
- Transkripsi bahasa Indonesia dengan Whisper large-v3 dan pengenalan pembicara per track dengan SpeakerKit.
- Nama pembicara diambil dari perkenalan diri.
- Tanda `(?)`, `[ucapan tidak tertranskrip]`, `[bicara bersamaan, tidak tertranskrip]`, dan `[rekaman terputus]` untuk bagian yang meragukan atau hilang.
- Transkripsi ulang untuk ucapan yang dilewati Whisper, dan penyaringan teks karangan saat hening.
- Level kedua track, peringatan track sunyi, dan sambung ulang otomatis saat perangkat audio berubah.
- Laporan kesehatan rekaman di akhir. Rekaman lossless tidak pernah dihapus otomatis.

# Notulis: dokumen desain

Tanggal: 2026-12-23
Status: disetujui, dengan perubahan 2026-12-23 (lihat [Perubahan](#perubahan))

## Tujuan

Notulis merekam meeting online di MacBook Air M4 dan menghasilkan transkrip lengkap. Pemakainya mengikuti meeting penting yang informasinya tidak boleh terlupa. Transkripnya dipakai untuk mengolah data dan memetakan informasi apa saja yang disampaikan.

Dua kegagalan terburuk adalah ucapan yang hilang tanpa tanda dan teks salah yang terlihat meyakinkan. Kalau ada pilihan antara hasil yang rapi dan hasil yang jujur, pilih yang jujur.

## Batasan

- Semua proses berjalan lokal. Tidak ada cloud, API berbayar, atau pengiriman audio maupun teks keluar dari Mac. Mengunduh model satu kali diperbolehkan.
- Platform meeting: Zoom (aplikasi desktop), Google Meet (browser), Microsoft Teams, dan lainnya. Audio diambil di tingkat sistem, tanpa integrasi per platform.
- Bahasa meeting: Indonesia campur istilah Inggris.
- Dijalankan lewat Terminal. Transkrip diproses setelah meeting selesai.
- Kondisi default adalah **tanpa earphone**.
- Repo GitHub bersifat **public** dan hanya berisi source code serta file yang dibutuhkan proyek.

## Cara pakai

```
notulis start              # default: tanpa earphone, suara keluar dari speaker
notulis start --earphone   # suara meeting hanya terdengar di earphone/headset
```

Ctrl+C menghentikan rekaman, lalu pemrosesan langsung berjalan. Mode yang aktif ditampilkan saat mulai. Selama merekam, level kedua track terus ditampilkan.

```
notulis process <folder>   # memproses rekaman yang pemrosesannya gagal atau terputus
```

`process` memakai pipeline yang sama dengan `start`. Mode tersimpan bersama rekaman dan bisa diganti lewat opsi, selama rekaman lossless masih ada.

```
notulis setup              # mengunduh dan menyiapkan model, satu kali
```

## Output

Setiap meeting punya satu folder di `~/Meetings/`, di luar folder proyek:

```
~/Meetings/2026-12-23_14-00/
├── audio.m4a                 # AAC; kiri: audio sistem, kanan: mic asli
├── transkrip.md              # tanpa label
├── transkrip-pembicara.md    # dengan label
├── rekaman.caf               # rekaman asli lossless, dihapus sendiri oleh pemakai
├── rekaman.json              # mode, jam mulai, bagian yang hilang, kejadian selama merekam
└── kesehatan.txt             # laporan kesehatan rekaman
```

Kedua transkrip berasal dari segmen yang sama. Header memuat tanggal, jam mulai, durasi, dan mode. Waktu dihitung dari awal rekaman.

```
[00:01:12 – 00:01:16 | 4 dtk] Halo semua, nama saya Budi.
```
```
[00:01:12 – 00:01:16 | 4 dtk] Budi: Halo semua, nama saya Budi.
[00:01:17 – 00:01:19 | 2 dtk] Pembicara 2: Halo, Mas.
```

Ucapan yang terdengar tetapi tidak menghasilkan teks, dan bagian yang tidak terekam, tetap mendapat baris:

```
[00:01:32 – 00:01:36 | 4 dtk] [ucapan tidak tertranskrip] (?)
[00:01:50 – 00:01:52 | 2 dtk] Pembicara 3: [bicara bersamaan, tidak tertranskrip] (?)
[00:20:10 – 00:20:14 | 4 dtk] [rekaman terputus: <alasan>]
```

Bagian yang meragukan diberi tanda `(?)`. Ucapan yang bertumpuk ditulis sebagai segmen terpisah, diurutkan menurut waktu mulai.

## Alur

1. **Rekam** audio sistem dan mic sebagai dua track lossless dengan acuan waktu yang sama.
2. **Siapkan track mic** sesuai mode:
   - Default: hapus gema dari mic dengan audio sistem sebagai acuan.
   - `--earphone`: lewati langkah ini.
3. **Transkrip** tiap track, dengan waktu dan tingkat keyakinan per kata.
4. **Diarization per track.** Pembicara di track sistem dan track mic selalu dianggap orang berbeda. Track mic boleh berisi lebih dari satu orang.
5. **Buang sisa duplikat**, hanya di mode default. Teks mic dihapus hanya kalau kata dan waktunya cocok dengan track sistem **dan** suara mic setelah dibersihkan sangat lemah. Kalau ragu, teks dipertahankan dan diberi `(?)`.
6. **Gabungkan** kedua track menurut waktu, lalu beri nomor Pembicara 1, 2, dst. sesuai urutan pertama bicara.
7. **Ganti label dengan nama** kalau pembicara memperkenalkan diri.
8. **Tulis transkrip dan kompres audio** ke AAC. Rekaman lossless tidak pernah dihapus otomatis; lokasi dan ukurannya ditampilkan supaya pemakai bisa menghapusnya sendiri.
9. **Tampilkan kesehatan rekaman**: durasi tiap track, bagian yang hilang, bagian sunyi, dan pergeseran waktu. Laporan yang sama disimpan ke `kesehatan.txt` sebelum transkripsi dimulai.

Teks yang muncul di bagian tanpa pembicara **dan** hening dibuang sebagai karangan Whisper. Kalau hanya salah satu yang terpenuhi, teksnya dipertahankan dan diberi `(?)`.

### Kenapa ada dua mode

Dengan earphone, mic tidak menangkap suara peserta, sehingga penghapusan gema tidak ada gunanya. Melewatinya menghemat komputasi dan menghindari risiko suara pemakai ikut terkikis.

Percabangan hanya ada di langkah 2 dan 5. Langkah lain sama persis.

Default-nya tanpa earphone karena salah pilih ke arah ini hanya membuang komputasi. Sebaliknya, memakai `--earphone` saat suara keluar dari speaker membuat ucapan peserta muncul dua kali. Kalau pemakai mungkin melepas earphone di tengah meeting, pakai mode default.

Deteksi earphone otomatis tidak dibuat: speaker Bluetooth dan headset Bluetooth sulit dibedakan dengan andal.

### Jumlah peserta

- `--peserta N` adalah jumlah orang **berbeda** di audio sistem sepanjang meeting, tidak termasuk pemakai. Tanpa opsi ini jumlahnya ditebak.
- Saat merekam, `+` menambah satu orang dan `-` membatalkan salah tekan. Yang keluar tidak dikurangi dan yang masuk lagi tidak ditambah. Perubahan langsung ditulis ke `rekaman.json`.
- `process --peserta N` mengganti jumlah yang tercatat, untuk memperbaiki setelah meeting.
- Untuk satu peserta, semua suara di track sistem mendapat satu label. Track mic tetap ditebak.

### Aturan nama pembicara

- Nama diambil hanya dari perkenalan diri yang jelas, seperti "nama saya Budi", "perkenalkan, saya Budi", atau "my name is Budi".
- Semua ucapan pembicara itu ikut berganti label, termasuk yang sebelum perkenalan.
- Menyebut orang lain ("ini Budi dari tim A") dan kalimat seperti "saya setuju" tidak mengubah label.
- Kalau ragu, tetap Pembicara N. Nama yang salah lebih buruk daripada tanpa nama.

## Keandalan rekaman

- Rekaman tetap bisa dipulihkan kalau program atau Mac mati di tengah meeting.
- Rekaman lossless tidak pernah dihapus otomatis.
- Izin yang kurang, disk yang tidak cukup, atau perangkat audio yang gagal dibuka menghentikan program di awal dengan pesan jelas.
- Kalau sebuah track terus sunyi saat merekam, program memberi peringatan. Untuk mic batasnya 5 detik, atau 30 detik kalau mic terbukti memotong hening (headset dengan peredam bising). Core Audio tap tanpa izin menghasilkan nol tanpa error, jadi tap diperiksa di awal dan saat lama hening dengan nada 1 kHz pada -100 dBFS yang tidak terdengar.
- Perpindahan perangkat audio di tengah meeting (misalnya earphone dicabut) tidak boleh menghentikan rekaman diam-diam.
- Mac dicegah tidur karena idle selama merekam dan memproses.

## Pendekatan yang dipertimbangkan

- **A. Satu program Swift (dipilih).** WhisperKit untuk transkripsi dan SpeakerKit untuk diarization, dari Argmax Open-Source SDK. Akses audio macOS langsung dan satu bahasa.
- **B. Perekam Swift dan pemrosesan Python.** Pilihan model lebih banyak, termasuk Qwen3-ASR lewat MLX, tetapi ada dua runtime yang harus dirawat. Tidak dipakai: Qwen3-ASR dilewati (lihat Perubahan).
- **C. Fork HushScribe.** Tidak menyimpan audio, butuh macOS 26, dan arah produknya berbeda.

Untuk penghapus gema, pilihan pertama adalah [LocalVQE](https://github.com/localai-org/LocalVQE) (Apache-2.0, C API). Pembuat [MimicScribe](https://github.com/MimicScribe/dtln-aec-coreml) pindah ke sana dari DTLN-aec karena lebih tahan selisih waktu antara mic dan audio sistem. Peredam gema bawaan Apple tidak dipakai karena bisa mengecilkan suara aplikasi lain, termasuk meeting itu sendiri.

## Pembuktian

Pemilik proyek memutuskan pada 2026-12-23 untuk tidak menjalankan tes manual dan menerima risikonya. Pembuktian dilakukan dengan data publik dan meeting simulasi:

1. **Akurasi teks.** WER Whisper large-v3 pada FLEURS Indonesia.
2. **Meeting dua track.** Simulasi dengan beberapa pembicara, gema di mic memakai respons speaker-ke-mic yang diukur di Mac ini, ucapan bertumpuk, jeda panjang, perkenalan nama, dan selisih jam. Ukurannya WER per track, ucapan hilang tanpa tanda, duplikat, dan ketepatan label.
3. **Keandalan.** Rekaman terputus dan rekaman panjang.

Yang **belum** dibuktikan: meeting sungguhan di Zoom, Google Meet, atau Teams. Hasil dan batasnya dicatat di [docs/PROGRESS.md](../../PROGRESS.md).

Target awal paling banyak 1 kata salah per 100 kata (99%). **Target ini belum tentu tercapai** oleh transkripsi otomatis lokal, dan angka sebenarnya selalu dilaporkan apa adanya.

Risiko yang sudah diketahui:

- Saat pemakai dan peserta bicara bersamaan tanpa earphone, ucapan pemakai bisa rusak. Skor kualitas suara LocalVQE untuk kondisi ini sekitar 2,4–2,6 dari 5 pada benchmark mereka.
- Label pembicara akan kadang salah. Diarization error rate pyannote community-1 pada meeting berbahasa Inggris sekitar 17–20%. Target 99% berlaku untuk teks, bukan label.
- Whisper bisa mengarang teks saat hening.
- Mic tetap merekam saat pemakai mute di aplikasi meeting. Obrolan di ruangan ikut masuk transkrip. README harus menyebutkan ini.

## Di luar MVP

- Rangkuman otomatis: ide bagus, dikerjakan setelah MVP dan tetap lokal.
- Teks live, aplikasi GUI, deteksi meeting otomatis, dan pengenalan suara lintas meeting.

## Diserahkan ke pembangun

Struktur kode, format lossless, ambang keyakinan untuk `(?)`, ambang pembuangan duplikat, bitrate AAC, dan strategi penggabungan diarization. Tentukan ambang dari hasil tes, bukan tebakan.

## Perubahan

2026-12-23, semuanya keputusan pemilik proyek:

- Tes manual (Zoom, Google Meet, rekaman 30 menit) dibatalkan dan diganti simulasi.
- Qwen3-ASR dilewati. Whisper large-v3 langsung dipakai, bahasa dikunci ke Indonesia.
- Rekaman lossless tidak lagi dihapus otomatis.
- Level kedua track ditampilkan selama merekam, dan kesehatan rekaman di akhir.
- Laporan kesehatan juga disimpan sebagai `kesehatan.txt`.

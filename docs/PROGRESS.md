# Perkembangan Notulis

Terakhir diperbarui: 2026-12-24. Perilaku yang dituju ada di [dokumen desain](superpowers/specs/2026-12-23-notulis-design.md).

Tanda: **[nyata]** diuji di perangkat asli, **[simulasi]** hanya diuji dengan data buatan, **[asumsi]** belum diuji.

## Status

MVP v0.1.0 selesai dan lolos uji simulasi. Sudah dipakai di dua panggilan Discord sungguhan (29 detik dan 11 menit) dengan headset Bluetooth: perekamannya berhasil, tetapi **transkrip obrolan campuran Bali dan bahasa gaul belum bisa diandalkan**.

## Selesai

- Tahap 1: Argmax SDK, LocalVQE, dan tes Swift bisa dibangun tanpa Xcode. **[nyata]**
- Prototipe perekam: dua track bersuara, 48 detik tanpa lompatan, mic tertinggal 42,4 ms dari audio sistem di awal dan akhir, file dari `kill -9` tetap terbaca, tap mati ditolak saat mulai. **[nyata]**
- Nada pemeriksa 1 kHz pada -100 dBFS terbaca tap di volume 100, 0, dan mute, dan tidak bisa dibedakan dari derau ruangan oleh mic. **[nyata]**
- Perekam produk: sambungan Core Audio, Ctrl+C, dan `kill -9`. Rekaman 10 menit: 599,74 detik terekam dari 599,84 detik jam, tanpa bagian hilang, RAM 26 MB. **[nyata, tanpa membuka mic]**
- Sambung ulang saat perangkat berganti, peringatan sunyi, dan pengisian bagian hilang. **[simulasi]**
- Pemrosesan lengkap di mode default dan `--earphone`. **[simulasi]**

- Alur `start` → Ctrl+C → transkrip di kedua mode, dari program terpasang. **[nyata, 7 detik, tanpa mic]**
- Pemulihan: file terpotong di tengah frame, bagian terputus, `rekaman.json` rusak, dan `process` yang dihentikan paksa lalu diulang. **[simulasi]**
- Laporan kesehatan disimpan sebagai `kesehatan.txt` sebelum transkripsi dimulai. **[nyata, 7 detik, tanpa mic]**
- Perekam produk dengan mic menyala, mode `--earphone`, 11:13 tanpa bagian hilang yang tercatat dan ditutup normal. **[nyata]**
- Peringatan mic untuk headset yang memotong hening: rekaman nyata diputar ulang lewat logika perekam, 10 peringatan palsu menjadi 0. Peringatan setelah 30 detik sunyi hanya diuji dengan sumber tiruan. **[simulasi]**
- `--peserta 1` di panggilan nyata 11 menit: satu peserta yang terpecah menjadi 4 label menjadi 1 label. **[nyata]**
- Tombol `+` dan `-` saat merekam, tersimpan ke `rekaman.json`, dan Terminal kembali normal setelah Ctrl+C. **[nyata, 8 detik, Terminal tiruan, tanpa mic]**

## Hasil tes

FLEURS Indonesia, 100 kalimat tanpa angka, 1.840 kata: **WER 6,8%** (ganti 103, hilang 5, tambah 17).

Meeting simulasi, dinilai dengan aturan akhir. "Rusak berat" berarti lebih dari separuh kata satu ucapan hilang.

| Meeting | WER sistem | WER mic | Rusak berat | Tanpa tanda | Duplikat gema | Label pembicara benar |
|---|---|---|---|---|---|---|
| uji_gema, 6 menit | 22,8% | 15,5% | 8 | 1 | 0 | 87% |
| uji_keras, 6 menit | 11,2% | 15,8% | 2 | 0 | 1 | 87% |
| uji_earphone, 6 menit | 19,6% | 9,0% | 6 | 0 | 0 | 84% |
| panjang, 60 menit | 15,7% | 15,7% | 47 | 13 | 6 | 87% |

Meeting 60 menit tidak pernah dipakai menyetel. Tidak ada kata benar yang terbuang. Proses 25:30 (bersamaan dengan tes lain), memori puncak 2,1 GB. Selisih jam 40 ppm terukur 132 ms (dibuat 144 ms).

Simulasi: `uji/simulasi.py` dengan benih 11 (gema, drift 30), 12 (gema +6 dB, mic -12), 13 (earphone, drift 30), 21 (60 menit, drift 40, hening 300). Sekitar 30% giliran bertumpuk. Respons gema diambil dari rekaman prototipe di Mac ini.

Target 99% tidak tercapai.

### Panggilan Discord nyata, 2026-12-23

11 menit, mode `--earphone`, headset Bluetooth, campuran bahasa Indonesia gaul dan Bali. **Belum ada teks acuan, jadi WER tidak diketahui**; angka keyakinan di bawah berasal dari Whisper, bukan ukuran akurasi.

| Track | Kata | Keyakinan < 0,7 | Pembicara terdeteksi |
|---|---|---|---|
| Sistem | 521 | 41% | 4 (dua di antaranya masing-masing sekitar 3 detik) |
| Mic | 275 | 39% | 1 |

- 126 dari 155 segmen bertanda `(?)`. "Terima kasih" muncul di 9 segmen, semuanya bertanda.
- 78% sampel mic nol persis; 159 kali sunyi minimal 1 detik, terpanjang 8,6 detik. 26 celah nol 20–200 ms di tengah ucapan, dan 89 dari 391 kali suara kembali di atas -45 dB dalam 40 ms, jadi awal kata mungkin terpotong.
- Track sistem sama ragunya dengan mic, jadi mic yang terpotong bukan penyebab utama.
- Memproses rekaman yang sama dua kali memberi beberapa baris berbeda, dan satu baris kehilangan tanda `(?)`.
- Proses ulang: 4:07.
- Pemilik memastikan hanya ada satu peserta di track sistem, jadi 4 label di sana salah.
- Acuan 17 detik dari pemilik: bagian itu seluruhnya bahasa Indonesia tidak baku dan tetap rusak, jadi bahasa Bali bukan satu-satunya penyebab. Dua "terima kasih" dari mic di sana menimpa ucapan asli, bukan muncul saat hening.
- Percobaan pada 17 detik itu, 9 potongan audio, masing-masing diulang 3 kali: memotong lebih dekat ke ucapan dan prompt bahasa gaul umum sama-sama memunculkan lebih banyak kata yang benar. Prompt juga menambahkan kata yang tidak diucapkan. Ucapan mic yang pendek tetap salah di semua cara. Belum cukup untuk mengubah produk.

## Masih asumsi

- Meeting sungguhan di Zoom, Google Meet, dan Teams.
- Mode default (tanpa earphone) di panggilan nyata, dan rekaman nyata lebih dari 11 menit.
- Seberapa besar pengaruh bahasa Bali, bahasa gaul, dan panjang potongan terhadap teks yang rusak.
- `--peserta` 2 atau lebih pada meeting nyata dengan beberapa peserta, dan tombol `+` saat ada yang benar-benar bergabung.
- Pergantian perangkat dan izin yang dicabut di tengah rekaman nyata.
- Kualitas penghapusan gema dengan orang bicara langsung di ruangan.

## Masalah yang diketahui

- Whisper tidak punya bahasa Bali, dan bahasanya dipaksa `id`. Kata Bali bisa berubah menjadi kata Indonesia yang mirip bunyinya.
- Headset yang memotong hening bisa ikut memotong awal kata. Ini terjadi sebelum audio sampai ke Notulis.
- Dua peserta yang bicara bersamaan tercampur di satu track; biasanya hanya satu yang tertulis. Sekitar 1 dari 4 ucapan yang rusak berat tidak bertanda.
- Whisper menambahkan "terima kasih" dan "hai" di mic. Ditandai, tetapi tidak dibuang kalau menempel pada ucapan.
- Tanpa `--peserta`, satu orang bisa mendapat lebih dari satu nomor pembicara. Perkenalan yang ragu juga tidak dipakai sebagai nama.

## Langkah berikutnya

1. Buat teks acuan 2–3 menit dari panggilan nyata (disimpan di luar repo), lalu ukur WER-nya.
2. Uji prompt bahasa gaul dan Bali, dan potongan audio yang lebih pendek, terhadap teks acuan itu.
3. Setel ulang ambang kalau hasil nyata berbeda dari simulasi.
4. Rangkuman otomatis lokal (di luar MVP).

## Keputusan

| Tanggal | Keputusan | Alasan |
|---|---|---|
| 2026-12-23 | Tes manual dibatalkan | Keputusan pemilik; risikonya diterima. Diganti data publik dan simulasi. |
| 2026-12-23 | Whisper large-v3, bahasa `id`; Qwen3-ASR dilewati | Keputusan pemilik. |
| 2026-12-23 | Rekaman lossless tidak pernah dihapus otomatis | Keputusan pemilik. |
| 2026-12-23 | Pemotong audio sendiri, bukan bawaan WhisperKit 1.2.0 | Bawaannya bisa melewatkan sampai 1 detik terakhir dan hanya mencatat potongan gagal di log. |
| 2026-12-23 | Karangan dibuang hanya kalau tidak ada pembicara dan audionya hening | "Terima kasih" karangan punya keyakinan sampai 1,0, jadi ambang keyakinan tidak cukup. |
| 2026-12-23 | Bagian berisi ucapan tanpa kata ditranskrip ulang sendirian | Whisper pernah melewati satu ucapan 5 detik di tengah potongan panjang. |
| 2026-12-23 | LocalVQE v1.4-AEC, bukan v1.3 | Dua simulasi gema keras. WER mic v1.4 banding v1.3: 14,1% dan 20,7% di yang pertama, 13,7% dan 13,2% di yang kedua (hampir seri). Proses v1.4 lebih cepat: 2:53 banding 4:27 untuk 6 menit audio. |
| 2026-12-23 | `redamanGema` 15 dB | Dibanding 12 dB, sisa gema yang tertangkap sama (8/10), kata pemakai yang terancam turun dari 10 ke 3 (dari 431). |
| 2026-12-23 | `kataRagu` 0,7 | Pada dua meeting uji menangkap 75/143 kata salah dan menandai 50/914 kata benar. Pada 0,5: 38 dan 8. |
| 2026-12-23 | Satu kata yang menempel pada ucapan sah tidak pernah dibuang | Dua kata "kita" yang benar sempat terbuang. |
| 2026-12-23 | "Terima kasih" selalu diberi `(?)` | Whisper menambahkannya di ujung ucapan asli dengan keyakinan sampai 0,99. |
| 2026-12-24 | Peringatan mic sunyi setelah 30 detik, bukan 5, untuk mic yang terbukti memotong hening | Jeda nol terpanjang di panggilan nyata 8,6 detik. Mic lain tetap 5 detik. Akibatnya, headset yang benar-benar mati di tengah rekaman baru diperingatkan setelah 30 detik; penunjuk SUNYI di layar tetap langsung muncul. |
| 2026-12-24 | Peserta yang bergabung ditambah dengan tombol `+`, bukan dideteksi otomatis | Tebakan otomatis memecah satu orang menjadi 4 label. Kalau lupa menekan, `process --peserta` memperbaikinya tanpa merekam ulang. |

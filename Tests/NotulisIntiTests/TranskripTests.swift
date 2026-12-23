import Foundation
import Testing
@testable import NotulisInti

/// "halo semua" mulai detik t, tiap kata 0,4 detik dengan jarak 0,1.
func ucap(_ s: String, _ t: Double, ragu: Bool = false) -> [Kata] {
  s.split(separator: " ").enumerated().map { Kata(String($1), t + Double($0) * 0.5, t + Double($0) * 0.5 + 0.4, ragu: ragu) }
}
func rata(_ n: Double, _ rms: Float) -> Selubung { Selubung(rms: Array(repeating: rms, count: Int(n / Selubung.langkah))) }

@Suite struct `Pembuangan duplikat` {
  let a = Ambang()
  let sis = ucap("anggaran proyek sudah disetujui", 10)

  @Test func `gema yang cocok dan nyaris habis dibuang`() {
    let h = Duplikat.buang(mic: ucap("anggaran proyek sudah disetujui", 10.05), sistem: sis, asli: rata(20, 0.1), bersih: rata(20, 0.001), ambang: a)
    #expect(h.kata.isEmpty); #expect(h.dibuang.count == 4)
  }
  @Test func `kata sama yang diucapkan pemakai dengan jelas tetap ada dan ditandai`() {
    let h = Duplikat.buang(mic: ucap("anggaran proyek", 10.05), sistem: sis, asli: rata(20, 0.1), bersih: rata(20, 0.09), ambang: a)
    #expect(h.kata.count == 2); #expect(h.kata.allSatisfy { $0.ragu }); #expect(h.dibuang.isEmpty)
  }
  @Test func `kata berbeda yang lemah tidak dibuang`() {
    let h = Duplikat.buang(mic: ucap("tunggu sebentar", 10), sistem: sis, asli: rata(20, 0.1), bersih: rata(20, 0.001), ambang: a)
    #expect(h.kata.count == 2); #expect(h.kata.allSatisfy { $0.ragu })
  }
  @Test func `kata sama di waktu lain tidak dianggap duplikat`() {
    let h = Duplikat.buang(mic: ucap("anggaran", 15), sistem: sis, asli: rata(20, 0.1), bersih: rata(20, 0.09), ambang: a)
    #expect(h.kata == ucap("anggaran", 15))
  }
  @Test(arguments: [("setuju", "setuju.", true), ("disetujui", "disetuju", true), ("ya", "yg", false), ("tidak", "sudah", false), ("", "", false)])
  func `kemiripan kata`(a: String, b: String, sama: Bool) { #expect(Duplikat.mirip(a, b) == sama) }
}

@Suite struct `Penggabungan track` {
  let a = Ambang()

  @Test func `ucapan bertumpuk antar track menjadi segmen terpisah menurut waktu mulai`() {
    let h = Perakit.gabung(sistem: (ucap("kita mulai rapatnya sekarang", 1), [Giliran(0, 1, 3)]),
                           mic: (ucap("sebentar dulu", 1.6), [Giliran(0, 1.6, 2.6)]), ambang: a)
    #expect(h.map(\.teks) == ["kita mulai rapatnya sekarang", "sebentar dulu"])
    #expect(h.map { $0.pembicara?.sumber } == [.sistem, .mic])
  }
  @Test func `nomor pembicara yang sama di dua track tetap orang berbeda`() {
    let h = Perakit.gabung(sistem: (ucap("halo", 5), [Giliran(0, 5, 6)]), mic: (ucap("hai", 1), [Giliran(0, 1, 2)]), ambang: a)
    let l = Nama.label(h)
    #expect(l[IdPembicara(.mic, 0)] == "Pembicara 1"); #expect(l[IdPembicara(.sistem, 0)] == "Pembicara 2")
  }
  @Test func `ganti pembicara, jeda, dan akhir kalimat memecah segmen`() {
    let k = ucap("satu dua", 0) + ucap("tiga empat.", 1) + ucap("lima", 2) + ucap("enam", 5)
    let h = Perakit.segmen(k, [Giliran(0, 0, 0.95), Giliran(1, 0.96, 6)], .sistem, a)
    #expect(h.map(\.teks) == ["satu dua", "tiga empat.", "lima", "enam"])
  }
  @Test func `kata di wilayah tumpang tindih satu track ditandai`() {
    let h = Perakit.segmen(ucap("a b c d", 0), [Giliran(0, 0, 2), Giliran(1, 0.9, 1.5)], .sistem, a)
    #expect(h.flatMap(\.kata).map(\.ragu) == [false, false, true, false])
  }
  @Test func `tidak ada kata yang hilang saat digabung`() {
    let s = ucap("a b c d e f g h", 0), m = ucap("i j k l", 1)
    let h = Perakit.gabung(sistem: (s, [Giliran(0, 0, 1), Giliran(1, 1.2, 2), Giliran(2, 9, 10)]), mic: (m, []), ambang: a)
    #expect(h.flatMap(\.kata).map(\.teks).sorted() == (s + m).map(\.teks).sorted())
  }
  @Test func `suara tanpa teks ditemukan`() {
    #expect(Perakit.tanpaTeks([Giliran(0, 0, 10)], ucap("a b", 0) + ucap("c", 8), minimal: 1.5) == [Rentang(1.2, 7.7)])
    #expect(Perakit.tanpaTeks([Giliran(0, 0, 1)], ucap("a b", 0), minimal: 1.5).isEmpty)
    #expect(Perakit.tanpaTeks([Giliran(0, 3, 6)], [], minimal: 1.5) == [Rentang(3, 6)])
  }
}

@Suite struct `Kehilangan dan karangan` {
  @Test func `orang kedua yang tertutup di track yang sama ditandai`() {
    let k = ucap("a b c d e f g h", 0)                      // semua kata milik pembicara 0
    let h = Perakit.gabung(sistem: (k, [Giliran(0, 0, 4), Giliran(1, 1, 3)]), mic: ([], []), ambang: Ambang())
    let tanda = h.filter { $0.teks.contains("[bicara bersamaan") }
    #expect(tanda.count == 1); #expect(tanda[0].pembicara == IdPembicara(.sistem, 1))
  }
  @Test func `kata yang diregangkan tidak menutupi ucapan yang hilang`() {
    let h = Perakit.tanpaTeks([Giliran(0, 0, 6)], [Kata("ke", 0, 0.3), Kata("kemuris.", 0.4, 6)], minimal: 1.5)
    #expect(h.count == 1); #expect(h[0].akhir == 6)
  }
  @Test func `satu kata yang menempel pada ucapan sah tidak dibuang`() {
    let k = [Kata("Kita", 1, 1.2), Kata("perlu", 1.2, 1.6), Kata("tes", 1.6, 2), Kata("sisa", 5, 5.3), Kata("gema", 5.3, 5.6), Kata("hai", 9, 9.3)]
    #expect(selamatkanTepi(k, buang: [true, false, false, true, true, true]) == [false, false, false, true, true, true])
  }
  @Test func `terima kasih selalu ditandai tetapi tidak dibuang`() {
    let h = Karangan.tandaiTerimaKasih(ucap("baik terima kasih, kita menerima kasih", 0))
    #expect(h.map(\.ragu) == [false, true, true, false, false, false])
  }
  @Test func `kata ulang disatukan`() {
    #expect(Perakit.satukanKataUlang(ucap("seolah -olah suhu -5", 0)).map(\.teks) == ["seolah-olah", "suhu", "-5"])
  }
  @Test func `selaan singkat tidak ditandai`() {
    let h = Perakit.gabung(sistem: (ucap("a b c d e f g h", 0), [Giliran(0, 0, 4), Giliran(1, 1, 1.5)]), mic: ([], []), ambang: Ambang())
    #expect(h.allSatisfy { !$0.teks.contains("[") })
  }
  @Test func `karangan saat hening dibuang, suara tanpa pembicara hanya ditandai`() {
    var r = [Float](repeating: 0.0005, count: 1000); for i in 500..<600 { r[i] = 0.05 }     // suara di detik 10–12
    let h = Karangan.saring(ucap("terima kasih", 5) + ucap("halo", 10.5) + ucap("ada", 15), [Giliran(0, 15, 16)], Selubung(rms: r))
    #expect(h.dibuang == 2); #expect(h.kata.map(\.teks) == ["halo", "ada"]); #expect(h.kata.map(\.ragu) == [true, false])
  }
}

@Suite struct `Nama pembicara` {
  func nama(_ s: String, ragu: Bool = false) -> String? { Nama.dariPerkenalan(Segmen(pembicara: .init(.sistem, 0), kata: ucap(s, 0, ragu: ragu))) }

  @Test(arguments: [("Halo semua, nama saya Budi.", "Budi"), ("Perkenalkan, saya Budi", "Budi"), ("Perkenalkan nama saya Siti Rahma dari tim data", "Siti Rahma"),
                    ("Hi, my name is Budi.", "Budi"), ("Nama saya adalah Budi, saya dari Bandung", "Budi"), ("nama aku Rina", "Rina")])
  func `perkenalan yang jelas`(s: String, n: String) { #expect(nama(s) == n) }

  @Test(arguments: ["ini Budi dari tim A", "saya setuju", "Saya Setuju dengan Budi", "nama saya sudah ada di daftar", "dia bilang nama saya Budi",
                    "kalau nama saya Budi gimana", "Nama saya. Budi tadi datang", "saya Budi", "nama saya", "nama proyeknya Garuda", "Pak Budi, silakan"])
  func `bukan perkenalan`(s: String) { #expect(nama(s) == nil) }

  @Test func `nama yang meragukan tidak dipakai`() { #expect(nama("nama saya Budi", ragu: true) == nil) }

  let a = IdPembicara(.sistem, 0), b = IdPembicara(.sistem, 1)
  func seg(_ p: IdPembicara, _ s: String, _ t: Double) -> Segmen { Segmen(pembicara: p, kata: ucap(s, t)) }

  @Test func `label berlaku juga untuk ucapan sebelum perkenalan`() {
    let s = [seg(a, "Halo semua", 0), seg(b, "Halo juga", 2), seg(a, "Nama saya Budi.", 4)]
    let t = Transkrip.tulis(s, berlabel: true, mulai: .init(timeIntervalSince1970: 0), durasi: 6, mode: .speaker)
    #expect(t.contains("] Budi: Halo semua")); #expect(t.contains("] Pembicara 2: Halo juga"))
  }
  @Test func `dua orang dengan nama sama tetap bernomor`() {
    #expect(Nama.label([seg(a, "nama saya Budi.", 0), seg(b, "nama saya Budi.", 2)]) == [a: "Pembicara 1", b: "Pembicara 2"])
  }
  @Test func `satu pembicara dengan dua nama tetap bernomor`() {
    #expect(Nama.label([seg(a, "nama saya Budi.", 0), seg(a, "nama saya Andi.", 2)]) == [a: "Pembicara 1"])
  }
}

@Suite struct `Format transkrip` {
  @Test func `sesuai dokumen desain`() {
    let s = [Segmen(pembicara: .init(.mic, 0), kata: [Kata("Halo", 72.2, 73), Kata("semua.", 73, 75.4, ragu: true)])]
    let z = TimeZone(identifier: "Asia/Jakarta")!, d = Date(timeIntervalSince1970: 1_798_009_200)
    let polos = Transkrip.tulis(s, berlabel: false, mulai: d, durasi: 3700, mode: .earphone, zona: z)
    let label = Transkrip.tulis(s, berlabel: true, mulai: d, durasi: 3700, mode: .earphone, zona: z)
    #expect(polos.contains("[00:01:12 – 00:01:16 | 4 dtk] Halo semua. (?)"))
    #expect(label.contains("[00:01:12 – 00:01:16 | 4 dtk] Pembicara 1: Halo semua. (?)"))
    #expect(polos.contains("- Tanggal: 23 Desember 2026")); #expect(polos.contains("- Jam mulai: 14:00"))
    #expect(polos.contains("- Durasi: 01:01:40")); #expect(polos.contains("earphone"))
  }
  @Test func `keterangan program tidak diberi nama pembicara`() {
    let h = Perakit.gabung(sistem: ([], []), mic: ([], []), kosong: [Rentang(3, 6)], hilang: [.init(detik: 1, durasi: 2, alasan: "mic dicabut")], ambang: Ambang())
    let t = Transkrip.tulis(h, berlabel: true, mulai: .now, durasi: 9, mode: .speaker)
    #expect(t.contains("2 dtk] [rekaman terputus: mic dicabut]")); #expect(t.contains("3 dtk] [ucapan tidak tertranskrip] (?)"))
    #expect(!t.contains("Pembicara 1"))
  }
}

@Suite struct Pemotongan {
  @Test(arguments: [0, 1, 16_000, 448_000, 448_001, 5_000_123]) func `mencakup semua sampel tanpa celah`(n: Int) {
    let r = Pemotong.potong([Float](repeating: 0.1, count: n))
    #expect(r.first?.lowerBound ?? 0 == 0); #expect(r.last?.upperBound ?? 0 == n)
    #expect(zip(r, r.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound }); #expect(r.allSatisfy { $0.count <= 448_000 && !$0.isEmpty })
  }
  @Test func `memotong di jeda`() {
    var x = [Float](repeating: 0.1, count: 16_000 * 40); for i in 16_000 * 20..<16_000 * 21 { x[i] = 0 }
    #expect((16_000 * 20...16_000 * 21).contains(Pemotong.potong(x)[0].upperBound))
  }
}

@Suite struct `Satu peserta` {
  @Test func `label yang terpecah disatukan dan giliran bertumpuk digabung`() {
    let g = Giliran.satuOrang([Giliran(3, 5, 6), Giliran(1, 0, 2), Giliran(2, 1, 4), Giliran(1, 1.5, 3)])
    #expect(g == [Giliran(0, 0, 4), Giliran(0, 5, 6)])
  }
}

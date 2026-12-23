import AVFoundation
import Foundation
import Testing
@testable import NotulisInti

func folderUji() throws -> URL {
  let u = FileManager.default.temporaryDirectory.appending(path: "notulis-uji-\(UUID())")
  try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
}
/// Derau bersuara, sama setiap kali dijalankan.
func derau(_ n: Int, benih: UInt64 = 1) -> [Float] {
  var s = benih &* 0x9E3779B97F4A7C15 | 1
  return (0..<n).map { _ in s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(Int64(bitPattern: s) >> 40) / Float(1 << 23) * 0.2 }
}

@Suite struct `File rekaman` {
  @Test func `isi kembali sama dan kanal tidak tertukar`() throws {
    let f = try folderUji(), u = f.appending(path: "r.caf"); defer { try? FileManager.default.removeItem(at: f) }
    let p = try PenulisRekaman(u); try p.tulis([0.5, -0.25, 0.1, 1.5]); try p.tulisHening(frame: 2); try p.tutup()
    let r = try PembacaRekaman(u); let x = r.baca(0..<99)
    #expect(r.frame == 4); #expect(zip(x, [0.5, -0.25, 0.1, 1, 0, 0, 0, 0]).allSatisfy { abs($0 - $1) < 1e-3 })
  }
  @Test func `file yang terpotong di tengah frame tetap terbaca`() throws {
    let f = try folderUji(), u = f.appending(path: "r.caf"); defer { try? FileManager.default.removeItem(at: f) }
    let p = try PenulisRekaman(u); try p.tulis([Float](repeating: 0.3, count: 2000)); try p.tutup()
    let d = try Data(contentsOf: u); try d.dropLast(3).write(to: u)
    #expect(try PembacaRekaman(u).frame == 999)
    #expect(try AVAudioFile(forReading: u).fileFormat.channelCount == 2)   // aplikasi lain juga bisa membukanya
  }
  @Test func `file asing ditolak`() throws {
    let f = try folderUji(), u = f.appending(path: "r.caf"); defer { try? FileManager.default.removeItem(at: f) }
    try Data("bukan audio".utf8).write(to: u); #expect(throws: Galat.self) { try PembacaRekaman(u) }
  }
  @Test func `16 kHz menjaga waktu, kanal, dan panjang di batas blok`() throws {
    let f = try folderUji(), u = f.appending(path: "r.caf"); defer { try? FileManager.default.removeItem(at: f) }
    let n = 48_000 * 21 + 100
    var x = [Float](repeating: 0, count: n * 2)
    for i in 0..<n { x[i * 2] = 0.5 * Float(sin(2 * .pi * 1000 * Double(i) / 48_000)) }
    let p = try PenulisRekaman(u); try p.tulis(x); try p.tutup()
    let r = try PembacaRekaman(u), s = r.track16k(.sistem)
    #expect(s.count == (n + 2) / 3); #expect(r.track16k(.mic).allSatisfy { $0 == 0 })
    let galat = s.indices.dropFirst(50).dropLast(50).map { abs(s[$0] - 0.5 * Float(sin(2 * .pi * 1000 * Double($0) / 16_000))) }.max()!
    #expect(galat < 0.002)
  }
  @Test func `AAC lengkap dengan kiri sistem dan kanan mic`() throws {
    let f = try folderUji(), u = f.appending(path: "r.caf"), m = f.appending(path: "audio.m4a"); defer { try? FileManager.default.removeItem(at: f) }
    let p = try PenulisRekaman(u); let d = derau(48_000 * 3); try p.tulis(d.flatMap { [$0, 0] }); try p.tutup()
    try PembacaRekaman(u).kompres(ke: m)
    let a = try AVAudioFile(forReading: m), b = AVAudioPCMBuffer(pcmFormat: a.processingFormat, frameCapacity: 200_000)!
    try a.read(into: b)
    let e = (0..<2).map { c in (0..<Int(b.frameLength)).reduce(Float(0)) { $0 + abs(b.floatChannelData![c][$1]) } }
    #expect(abs(Int(a.length) - 144_000) < 4800); #expect(e[0] > 100 * max(e[1], 1e-6))
  }
}

final class SumberTiruan: SumberAudio {
  let laju: Double, namaMic: String
  var antre: [Float] = [], hilang = 0, sambungUlang: String?, berhentiDipanggil = false
  init(_ nama: String = "Mic Mac", laju: Double = 48_000) { namaMic = nama; self.laju = laju }
  func ambil() -> [Float] { defer { antre = [] }; return antre }
  func ambilHilang() -> Int { defer { hilang = 0 }; return hilang }
  func perluSambungUlang() -> String? { sambungUlang }
  func berhenti() { berhentiDipanggil = true }
  func isi(_ detik: Double, sistem: Float = 0.1, mic: Float = 0.1) { antre += (0..<Int(detik * laju)).flatMap { _ in [sistem, mic] } }
}

@Suite struct `Sesi rekam` {
  final class Alat {
    var t = 100.0, kabar: [String] = [], berikut: [SumberTiruan] = [], tapHidup = true, jumlahCek = 0, selamaCek: (() -> Void)?, didengar: [Float] = []
    let folder: URL
    init() throws { folder = try folderUji() }
    deinit { try? FileManager.default.removeItem(at: folder) }
    func sesi(_ s: SumberTiruan, peserta: Int? = nil) throws -> SesiRekam {
      try SesiRekam(folder: folder, mode: .speaker, peserta: peserta, mulai: .init(timeIntervalSince1970: 0), sumber: s, jam: { self.t },
        sambung: { if self.berikut.isEmpty { throw Galat("tidak ada mic") }; return self.berikut.removeFirst() },
        cekTap: { _, tarik in self.jumlahCek += 1; self.selamaCek?(); self.didengar = try tarik(); return self.tapHidup }, kabar: { self.kabar.append($0) })
    }
    func jalan(_ r: SesiRekam, _ s: SumberTiruan, _ detik: Double, sistem: Float = 0.1, mic: Float = 0.1) throws {
      for _ in 0..<Int((detik / 0.2).rounded()) { t += 0.2; s.isi(0.2, sistem: sistem, mic: mic); try r.langkah() }
    }
    var rekaman: PembacaRekaman { get throws { try PembacaRekaman(folder.appending(path: "rekaman.caf")) } }
    var catatan: CatatanRekaman { get throws { try CatatanRekaman.baca(folder.appending(path: "rekaman.json")) } }
  }

  @Test func `rekaman biasa tersimpan utuh tanpa peringatan`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 10); try r.selesai()
    #expect(try a.rekaman.durasi == 10); #expect(a.kabar.isEmpty); #expect(try a.catatan.selesaiNormal); #expect(s.berhentiDipanggil)
  }
  @Test func `mic berganti: rekaman lanjut, diperingatkan, dan garis waktu tetap`() throws {
    let a = try Alat(), s = SumberTiruan(), baru = SumberTiruan("Headset", laju: 24_000), r = try a.sesi(s)
    try a.jalan(r, s, 5); s.sambungUlang = "mic berganti"; a.berikut = [baru]
    try a.jalan(r, s, 0.2); try a.jalan(r, baru, 5); try r.selesai()
    #expect(a.kabar.contains { $0.contains("PERINGATAN: mic berganti") }); #expect(a.kabar.contains { $0.contains("Headset") })
    #expect(abs(try a.rekaman.durasi - 10.2) < 0.1)
  }
  @Test func `perangkat hilang lalu kembali: jeda diisi hening dan dicatat`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 5)
    for _ in 0..<40 { a.t += 0.2; try r.langkah() }          // 8 detik tanpa data dan tanpa perangkat
    #expect(!r.level.tersambung)
    let baru = SumberTiruan(); a.berikut = [baru]
    for _ in 0..<6 { a.t += 0.2; try r.langkah() }
    #expect(r.level.tersambung)
    try a.jalan(r, baru, 5); try r.selesai()
    let h = try a.catatan.hilang
    #expect(h.count == 1); #expect(abs(h[0].detik - 5) < 0.01); #expect(h[0].durasi > 8 && h[0].durasi < 9.3)
    #expect(abs(try a.rekaman.durasi - (a.t - 100)) < 0.3)
  }
  @Test func `perangkat tidak pernah kembali: durasi tetap sesuai jam`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 5); for _ in 0..<50 { a.t += 0.2; try r.langkah() }; try r.selesai()
    #expect(abs(try a.rekaman.durasi - 15) < 0.01); #expect(abs(try a.catatan.hilang[0].durasi - 10) < 0.01)
  }
  @Test func `Mac tidur: waktu tidur dihitung sebagai bagian hilang`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 5); a.t += 600; let baru = SumberTiruan(); a.berikut = [baru]
    try r.langkah(); try a.jalan(r, baru, 5); try r.selesai()
    #expect(abs(try a.rekaman.durasi - 610) < 0.5); #expect(a.kabar.contains { $0.contains("tidur") })
  }
  @Test func `mic sunyi total memunculkan peringatan`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 6, mic: 0)
    #expect(a.kabar.count == 1); #expect(a.kabar[0].contains("PERINGATAN: mic")); #expect(r.level.micSunyi > 5)
  }
  @Test func `headset yang memotong hening tidak diperingatkan saat pemakai diam sebentar`() throws {
    let a = try Alat(), s = SumberTiruan("Headset"), r = try a.sesi(s)
    for _ in 0..<3 { try a.jalan(r, s, 2); try a.jalan(r, s, 9, mic: 0) }
    #expect(a.kabar.count == 1)   // hanya jeda pertama: sifat headset belum diketahui
  }
  @Test func `headset yang memotong hening tetap diperingatkan kalau sunyi 30 detik`() throws {
    let a = try Alat(), s = SumberTiruan("Headset"), r = try a.sesi(s)
    try a.jalan(r, s, 1); try a.jalan(r, s, 2, mic: 0); try a.jalan(r, s, 1); try a.jalan(r, s, 29, mic: 0)
    #expect(a.kabar.isEmpty)
    try a.jalan(r, s, 2, mic: 0)
    #expect(a.kabar.count == 1); #expect(a.kabar[0].contains("PERINGATAN: mic (Headset)")); #expect(a.kabar[0].contains("memotong hening"))
  }
  @Test func `mic yang baru menyala setelah nol di awal tetap diperingatkan setelah 5 detik`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 2, mic: 0); try a.jalan(r, s, 1); try a.jalan(r, s, 6, mic: 0)
    #expect(a.kabar.count == 1)
  }
  @Test func `sifat headset lama tidak terbawa ke mic baru`() throws {
    let a = try Alat(), s = SumberTiruan("Headset"), baru = SumberTiruan("Mic Mac"), r = try a.sesi(s)
    try a.jalan(r, s, 1); try a.jalan(r, s, 2, mic: 0); try a.jalan(r, s, 1)
    s.sambungUlang = "mic berganti"; a.berikut = [baru]; try a.jalan(r, s, 0.2)
    try a.jalan(r, baru, 1); try a.jalan(r, baru, 6, mic: 0)
    #expect(a.kabar.contains { $0.contains("PERINGATAN: mic (Mic Mac)") })
  }
  @Test func `sistem hening tetapi tap hidup bukan peringatan`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 65, sistem: 0)
    #expect(a.jumlahCek == 2); #expect(a.kabar.allSatisfy { !$0.contains("PERINGATAN") })
  }
  @Test func `audio yang datang selama cek tap terbaca oleh cek dan tetap tertulis`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    a.selamaCek = { s.isi(1.5, sistem: 0.2); a.t += 1.5 }
    try a.jalan(r, s, 31, sistem: 0); try r.selesai()
    #expect(a.didengar.count == 144_000); #expect(abs(try a.rekaman.durasi - 32.5) < 1e-6)
  }
  @Test func `tap mati memunculkan peringatan dan sambung ulang`() throws {
    let a = try Alat(), s = SumberTiruan(), baru = SumberTiruan(), r = try a.sesi(s); a.tapHidup = false; a.berikut = [baru]
    try a.jalan(r, s, 31, sistem: 0)
    #expect(a.kabar.contains { $0.contains("TIDAK tertangkap") }); #expect(s.berhentiDipanggil); #expect(r.level.tersambung)
  }
  @Test func `frame yang dilompati perangkat dilaporkan`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 1); s.hilang = 4800; try a.jalan(r, s, 1); try r.selesai()
    #expect(abs(try a.catatan.hilang[0].durasi - 0.1) < 1e-6); #expect(a.kabar.contains { $0.contains("melompat") })
  }
  @Test func `peserta yang bergabung langsung tercatat di disk`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s, peserta: 1)
    try a.jalan(r, s, 3); try r.ubahPeserta(1)
    #expect(try a.catatan.peserta == 2)                       // sebelum selesai(), supaya aman kalau program mati
    #expect(abs(try a.catatan.kejadian[0].detik - 3) < 0.01)
  }
  @Test func `jumlah peserta tidak turun di bawah satu`() throws {
    let a = try Alat(), r = try a.sesi(SumberTiruan(), peserta: 1)
    try r.ubahPeserta(-1)
    #expect(try a.catatan.peserta == 1); #expect(a.kabar.isEmpty)
  }
  @Test func `tanpa jumlah awal, tombol peserta tidak mengubah tebakan otomatis`() throws {
    let a = try Alat(), r = try a.sesi(SumberTiruan())
    try r.ubahPeserta(1)
    #expect(try a.catatan.peserta == nil)
  }
  @Test func `catatan lama tanpa jumlah peserta tetap terbaca`() throws {
    let f = try folderUji(), u = f.appending(path: "r.json"); defer { try? FileManager.default.removeItem(at: f) }
    try Data(#"{"hilang":[],"kejadian":[],"mode":"earphone","mulai":"2026-12-23T14:20:15Z","selesaiNormal":true}"#.utf8).write(to: u)
    #expect(try CatatanRekaman.baca(u).peserta == nil)
  }
  @Test func `program mati mendadak: file dan catatan tetap terbaca`() throws {
    let a = try Alat(), s = SumberTiruan(), r = try a.sesi(s)
    try a.jalan(r, s, 3)                                      // selesai() tidak pernah dipanggil
    #expect(try a.rekaman.durasi == 3); #expect(try a.catatan.selesaiNormal == false); #expect(try a.catatan.mode == .speaker)
  }
}

@Suite struct `Kesehatan rekaman` {
  @Test func `bagian sunyi per track ditemukan`() throws {
    let f = try folderUji(), u = f.appending(path: "r.caf"); defer { try? FileManager.default.removeItem(at: f) }
    let p = try PenulisRekaman(u), d = derau(48_000 * 30)
    try p.tulis(d.indices.flatMap { i in [i < 48_000 * 12 ? 0 : d[i], (48_000 * 20..<48_000 * 23).contains(i) ? 0 : d[i]] }); try p.tutup()
    let k = Kesehatan.ukur(try PembacaRekaman(u), nil)
    #expect(k.sistem.sunyi.count == 1); #expect(abs(k.sistem.sunyi[0].akhir - 12) < 0.11)
    #expect(k.mic.sunyi.count == 1); #expect(abs(k.mic.sunyi[0].mulai - 20) < 0.11); #expect(abs(k.mic.sunyi[0].durasi - 3) < 0.11)
    #expect(k.laporan(mode: .speaker).contains("tidak ditutup normal"))
  }
  @Test func `sunyi yang sangat sering diringkas dengan jumlah dan yang terpanjang`() {
    var k = Kesehatan(); k.mic.sunyi = (0..<8).map { Rentang(Double($0) * 20, Double($0) * 20 + ($0 == 4 ? 9 : 2)) }
    let l = k.laporan(mode: .earphone)
    #expect(l.contains("8 kali, total 00:00:23, terpanjang 9 detik di 00:01:20")); #expect(l.contains("memotong hening"))
  }
  @Test func `pergeseran yang disuntikkan terukur`() throws {
    // Keterlambatan 40 ms yang melebar 1 ms tiap 10 detik.
    let L = 16_000, n = L * 60, s = derau(n)
    let m = (0..<n).map { i -> Float in let j = i - 640 - i / (L * 10) * 16; return (j >= 0 ? 0.1 * s[j] : 0) }
    let h = try #require(Pergeseran.ukur(sistem: s, mic: m))
    #expect(abs(h.akhir - h.awal - 4) <= 1.1); #expect(abs(h.awal - 40.5) < 1)
  }
  @Test func `tanpa gema pergeseran tidak dikarang`() { #expect(Pergeseran.ukur(sistem: derau(960_000), mic: derau(960_000, benih: 9)) == nil) }
}

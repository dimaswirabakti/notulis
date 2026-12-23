import Foundation
import NotulisInti
import SpeakerKit
import WhisperKit

/// Hasil model yang mahal dihitung. Disimpan hanya bila diminta, untuk menyetel ambang tanpa mengulang transkripsi.
struct Rincian: Codable {
  struct Track: Codable { var kata: [Kata], giliran: [Giliran], gagal: [Rentang] }
  var sistem: Track, mic: Track, rmsSistem: [Float], asli: [Float], bersih: [Float]
}

private struct SegmenUji: Encodable { var sumber: Sumber?, nomor: Int?, label: String?, kata: [Kata] }

/// @unchecked: WhisperKit tidak ditandai Sendable, tetapi SDK-nya sendiri menjalankan satu instance dari banyak task
/// (`transcribeWithOptions`), jadi pemakaian serentak memang didukung.
private struct Bersama: @unchecked Sendable { let w: WhisperKit }

struct Pemroses {
  var folder: URL, mode: Mode, peserta: Int? = nil, modelGema: String, simpanRincian = false, pakaiRincian = false

  private func info(_ s: String) { print(isatty(1) == 1 ? "\r\u{1B}[K\(s)" : s) }
  private func maju(_ s: String, _ p: Double) {
    guard isatty(1) == 1 else { return }
    print(String(format: "\r\u{1B}[K%@ %3.0f%%", s, min(1, p) * 100), terminator: ""); fflush(stdout)
  }

  func jalankan() async throws {
    let mulaiProses = Date()
    let caf = folder.appending(path: "rekaman.caf"), json = folder.appending(path: "rekaman.json")
    let r = try PembacaRekaman(caf)
    guard r.frame > 0 else { throw Galat("rekaman kosong") }
    let c = try? CatatanRekaman.baca(json)
    if c == nil { info("rekaman.json tidak terbaca. Jam mulai diambil dari waktu file dibuat.") }
    let mulai = c?.mulai ?? ((try? caf.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date())

    let sis = r.track16k(.sistem), micAsli = r.track16k(.mic)
    var sehat = Kesehatan.ukur(r, c)
    sehat.pergeseran = mode == .speaker ? Pergeseran.ukur(sistem: sis, mic: micAsli) : nil

    // Ditulis sebelum transkripsi supaya tetap ada kalau pemrosesan gagal.
    let laporan = sehat.laporan(mode: mode)
    try Data((laporan + "\n").utf8).write(to: folder.appending(path: "kesehatan.txt"), options: .atomic)

    var d = try await rincian(sis, micAsli)
    if peserta == 1 { d.sistem.giliran = Giliran.satuOrang(d.sistem.giliran) }   // juga untuk rincian yang dipakai ulang
    var ambang = Ambang(); ambang.terapkanLingkungan()
    let (segmen, dibuang, karangan) = Self.rakit(d, mode: mode, hilang: c?.hilang ?? [], ambang: ambang)
    if mode == .speaker { info("Duplikat gema yang dibuang dari track mic: \(dibuang) kata") }
    if karangan > 0 { info("Teks yang muncul di bagian hening dan dibuang: \(karangan) kata") }

    if simpanRincian || pakaiRincian {
      try JSONEncoder().encode(segmen.map { SegmenUji(sumber: $0.pembicara?.sumber, nomor: $0.pembicara?.nomor, label: $0.pembicara.flatMap { Nama.label(segmen)[$0] }, kata: $0.kata) })
        .write(to: folder.appending(path: "segmen.json"))
    }
    let durasi = r.durasi
    let polos = Transkrip.tulis(segmen, berlabel: false, mulai: mulai, durasi: durasi, mode: mode)
    let label = Transkrip.tulis(segmen, berlabel: true, mulai: mulai, durasi: durasi, mode: mode)
    try Data(polos.utf8).write(to: folder.appending(path: "transkrip.md"), options: .atomic)
    try Data(label.utf8).write(to: folder.appending(path: "transkrip-pembicara.md"), options: .atomic)
    info("Mengompres audio")
    try r.kompres(ke: folder.appending(path: "audio.m4a"))

    print("\n" + laporan)
    let ragu = segmen.filter { $0.kata.contains(where: \.ragu) }.count
    print("\nTranskrip: \(segmen.count) segmen, \(ragu) di antaranya punya tanda (?). Diproses dalam \(waktu(Date().timeIntervalSince(mulaiProses))).")
    for n in ["transkrip.md", "transkrip-pembicara.md", "audio.m4a", "kesehatan.txt"] { print("  \(folder.appending(path: n).path)") }
    let besar = (try? caf.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    print("""

      Rekaman asli TIDAK dihapus (\(String(format: "%.0f", Double(besar) / 1e6)) MB):
        \(caf.path)
      Setelah transkrip dan audio.m4a kamu periksa, hapus sendiri dengan:
        rm "\(caf.path)"
      """)
  }

  /// Bagian murni dari pemrosesan: dari hasil model ke segmen akhir.
  static func rakit(_ d: Rincian, mode: Mode, hilang: [CatatanRekaman.Hilang], ambang: Ambang) -> (segmen: [Segmen], duplikat: Int, karangan: Int) {
    func tandai(_ k: [Kata]) -> [Kata] {
      Karangan.tandaiTerimaKasih(Perakit.satukanKataUlang(k).map { var x = $0; x.ragu = x.ragu || x.yakin < ambang.kataRagu; return x })
    }
    let asli = Selubung(rms: d.asli), bersih = Selubung(rms: d.bersih)
    let (sis, k1) = Karangan.saring(tandai(d.sistem.kata), d.sistem.giliran, Selubung(rms: d.rmsSistem))
    var (mic, k2) = Karangan.saring(tandai(d.mic.kata), d.mic.giliran, bersih)
    var dibuang = 0
    let gema = { (r: Rentang) in mode == .speaker && asli.tingkat(r.mulai, r.akhir) - bersih.tingkat(r.mulai, r.akhir) >= ambang.redamanGema }
    var kosongMic = Perakit.tanpaTeks(d.mic.giliran, mic, minimal: ambang.tanpaTeks)
    if mode == .speaker {
      let h = Duplikat.buang(mic: mic, sistem: sis, asli: asli, bersih: bersih, ambang: ambang)
      mic = h.kata; dibuang = h.dibuang.count
      // Sisa gema tanpa kata bukan ucapan pemakai yang hilang.
      kosongMic.removeAll(where: gema)
    }
    let kosong = Perakit.tanpaTeks(d.sistem.giliran, sis, minimal: ambang.tanpaTeks) + kosongMic + d.sistem.gagal + d.mic.gagal
    return (Perakit.gabung(sistem: (sis, d.sistem.giliran), mic: (mic, d.mic.giliran), kosong: kosong, hilang: hilang, ambang: ambang, abaikan: gema), dibuang, k1 + k2)
  }

  private func rincian(_ sis: [Float], _ micAsli: [Float]) async throws -> Rincian {
    let url = folder.appending(path: "rincian.json")
    if pakaiRincian { return try JSONDecoder().decode(Rincian.self, from: Data(contentsOf: url)) }
    var mic = micAsli
    if mode == .speaker {
      mic = try Gema(model: modelGema).hapus(mic: micAsli, sistem: sis) { maju("Menghapus gema", $0) }
      info("Gema dihapus dari track mic")
    } else { info("Penghapusan gema dilewati (mode earphone)") }

    let w = try await Model.muatWhisper()
    let (ks, gs) = try await transkripsi(w, sis, "audio sistem")
    let (km, gm) = try await transkripsi(w, mic, "mic")
    let s = try await SpeakerKit(PyannoteConfig(downloadBase: Model.hub.path, modelFolder: Model.speaker.path, download: false, load: true, verbose: false))
    let ps = try await giliran(s, sis, "audio sistem", jumlah: peserta), pm = try await giliran(s, mic, "mic")
    await s.unloadModels()
    let us = await pulihkan(w, sis, ks, ps, "audio sistem"), um = await pulihkan(w, mic, km, pm, "mic")
    await w.unloadModels()
    let d = Rincian(sistem: .init(kata: us, giliran: ps, gagal: gs), mic: .init(kata: um, giliran: pm, gagal: gm),
                    rmsSistem: Selubung(sis).rms, asli: Selubung(micAsli).rms, bersih: Selubung(mic).rms)
    if simpanRincian { try JSONEncoder().encode(d).write(to: url) }
    return d
  }

  private static let opsi = DecodingOptions(language: "id", temperatureFallbackCount: 5, usePrefillPrompt: true, detectLanguage: false,
                                            skipSpecialTokens: true, wordTimestamps: true)

  /// Potongan dibuat sendiri: pemotong bawaan WhisperKit 1.2.0 melewatkan sampai 1 detik terakhir dan hanya mencatat potongan gagal di log.
  func transkripsi(_ w: WhisperKit, _ x: [Float], _ nama: String) async throws -> ([Kata], [Rentang]) {
    let opsi = Self.opsi
    let potongan = Pemotong.potong(x)
    let serentak = Int(ProcessInfo.processInfo.environment["NOTULIS_SERENTAK"] ?? "") ?? 2
    var hasil = [[Kata]?](repeating: nil, count: potongan.count), selesai = 0
    let b = Bersama(w: w)
    await withTaskGroup(of: (Int, [Kata]?).self) { grup in
      for i in potongan.indices {
        if i >= serentak, let (j, k) = await grup.next() {
          hasil[j] = k; selesai += 1; maju("Mentranskrip \(nama)", Double(selesai) / Double(potongan.count))
        }
        let p = Array(x[potongan[i]]), t0 = Double(potongan[i].lowerBound) / 16_000
        grup.addTask { (i, await Self.satuPotong(b, p, t0, opsi)) }
      }
      for await (j, k) in grup { hasil[j] = k; selesai += 1; maju("Mentranskrip \(nama)", Double(selesai) / Double(potongan.count)) }
    }
    let kata = hasil.flatMap { $0 ?? [] }
    let gagal = zip(potongan, hasil).filter { $0.1 == nil }.map { Rentang(Double($0.0.lowerBound) / 16_000, Double($0.0.upperBound) / 16_000) }
    info("Transkripsi \(nama): \(kata.count) kata" + (gagal.isEmpty ? "" : ", \(gagal.count) potongan GAGAL dan ditandai di transkrip"))
    return (kata, gagal)
  }

  /// Whisper kadang melewati satu ucapan utuh di dalam potongan panjang. Bagian yang menurut pengenal pembicara berisi ucapan
  /// tetapi tidak punya kata ditranskrip sekali lagi sendirian. Hasilnya selalu diberi `(?)`.
  private func pulihkan(_ w: WhisperKit, _ x: [Float], _ kata: [Kata], _ giliran: [Giliran], _ nama: String) async -> [Kata] {
    let (asli, _) = Karangan.saring(kata, giliran, Selubung(x))
    let kosong = Perakit.tanpaTeks(giliran, asli, minimal: 1).filter { $0.akhir - $0.mulai <= 28 }
    var baru: [Kata] = []
    for (i, r) in kosong.enumerated() {
      maju("Mengulang bagian kosong di \(nama)", Double(i) / Double(kosong.count))
      let a = max(0, Int((r.mulai - 0.3) * 16_000)), b = min(x.count, Int((r.akhir + 0.3) * 16_000))
      guard b > a, let k = await Self.satuPotong(Bersama(w: w), Array(x[a..<b]), Double(a) / 16_000, Self.opsi) else { continue }
      baru += k.filter { $0.tengah >= r.mulai - 0.2 && $0.tengah <= r.akhir + 0.2 }.map { var y = $0; y.ragu = true; return y }
    }
    if !kosong.isEmpty { info("Bagian kosong di \(nama) yang diulang: \(kosong.count), menghasilkan \(baru.count) kata") }
    return (kata + baru).sorted { $0.mulai < $1.mulai }
  }

  /// nil kalau gagal dua kali; pemanggil menandainya di transkrip.
  private static func satuPotong(_ b: Bersama, _ p: [Float], _ t0: Double, _ opsi: DecodingOptions) async -> [Kata]? {
    // Di bawah -66 dBFS tidak ada yang bisa didengar, sedangkan Whisper bisa mengarang.
    if (p.map(abs).max() ?? 0) < 5e-4 { return [] }
    let t1 = t0 + Double(p.count) / 16_000
    var hasil: [TranscriptionResult]?
    for _ in 0..<2 where hasil == nil { hasil = try? await b.w.transcribe(audioArray: p, decodeOptions: opsi) }
    guard let hasil else { return nil }
    var kata: [Kata] = []
    for s in hasil.flatMap(\.segments) {
      if let ws = s.words, !ws.isEmpty {
        kata += ws.compactMap { let t = $0.word.trimmingCharacters(in: .whitespaces), a = t0 + Double($0.start)
          // Setelah audio habis, Whisper kadang mengulang kalimat sebelumnya atau mengarang di bagian nol yang ditambahkannya sendiri.
          // Kalau ternyata ucapan asli yang salah waktu, bagian kosongnya tertangkap `pulihkan` atau diberi penanda.
          return t.isEmpty || a >= t1 ? nil : Kata(t, a, max(a, min(t1, t0 + Double($0.end))), yakin: Double($0.probability)) }
      } else {
        // Tanpa waktu per kata, teks tetap disimpan dengan waktu dibagi rata dan ditandai meragukan.
        let ws = s.text.split(separator: " "), d = Double(s.end - s.start) / Double(max(1, ws.count))
        kata += ws.enumerated().map { Kata(String($1), t0 + Double(s.start) + Double($0) * d, t0 + Double(s.start) + Double($0 + 1) * d, yakin: 0) }
      }
    }
    return kata
  }

  private func giliran(_ s: SpeakerKit, _ x: [Float], _ nama: String, jumlah: Int? = nil) async throws -> [Giliran] {
    guard (x.map(abs).max() ?? 0) >= 5e-4 else { return [] }
    maju("Mengenali pembicara di \(nama)", 0)
    let h = try await s.diarize(audioArray: x, options: PyannoteDiarizationOptions(numberOfSpeakers: jumlah, useExclusiveReconciliation: false))
    let semua = h.segments.flatMap { s in s.speaker.speakerIds.map { Giliran($0, Double(s.startTime), Double(s.endTime)) } }
    let g = jumlah == 1 ? Giliran.satuOrang(semua) : semua
    info("Pembicara di \(nama): \(Set(g.map(\.pembicara)).count)")
    return g
  }
}

extension Ambang {
  /// Untuk menyetel ambang pada simulasi tanpa membangun ulang.
  mutating func terapkanLingkungan() {
    let e = ProcessInfo.processInfo.environment
    if let v = e["NOTULIS_KATA_RAGU"].flatMap(Double.init) { kataRagu = v }
    if let v = e["NOTULIS_REDAMAN"].flatMap(Double.init) { redamanGema = v }
  }
}

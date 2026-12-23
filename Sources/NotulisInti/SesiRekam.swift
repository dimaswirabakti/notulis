import AVFoundation
import Foundation

/// Satu sambungan ke perangkat audio. Implementasi aslinya memakai Core Audio; tes memakai tiruan.
public protocol SumberAudio: AnyObject {
  var laju: Double { get }
  var namaMic: String { get }
  /// Frame yang sudah tersedia, interleaved [sistem, mic]. Lompatan sudah diisi hening oleh sumber.
  func ambil() -> [Float]
  /// Jumlah frame yang hilang di dalam sumber sejak panggilan terakhir.
  func ambilHilang() -> Int
  /// Perangkat berubah (mic default berganti, laju berubah) sehingga sambungan harus dibuat ulang.
  func perluSambungUlang() -> String?
  func berhenti()
}

/// Logika merekam tanpa ketergantungan pada perangkat: garis waktu, pemulihan, dan peringatan.
/// `langkah()` dipanggil berkala oleh program.
public final class SesiRekam {
  public struct Level: Sendable { public var sistem = -120.0, mic = -120.0, sistemSunyi = 0.0, micSunyi = 0.0, tersambung = true }

  private let penulis: PenulisRekaman
  private let urlCatatan: URL
  public private(set) var catatan: CatatanRekaman
  private let sambung: () throws -> any SumberAudio
  private let jam: () -> Double           // detik jam dinding, tetap berjalan saat Mac tidur
  /// Menerima laju dan pengambil audio. Audio yang diambil selama cek tetap ditulis ke file.
  public typealias CekTap = (_ laju: Double, _ tarik: () throws -> [Float]) throws -> Bool
  private let cekTap: CekTap
  private let kabar: (String) -> Void
  private var sumber: (any SumberAudio)?
  private var pengubah: PengubahLaju?
  private let jamAwal: Double
  private var jamLangkah: Double, dataTerakhir: Double, cobaLagi = 0.0
  private var alasanPutus = "", putusSejak: Double?
  private var nolSistem = 0, nolMic = 0, cekSistemPada = 30.0, ingatMicPada = 5.0
  /// Headset dengan peredam bising mengirim nol persis di antara ucapan. Dikenali dari mic yang bersuara, nol minimal 1 detik,
  /// lalu bersuara lagi. Nol di awal tidak dihitung karena perangkat bisa baru menyala.
  private var micPernahBersuara = false, micMemotongHening = false
  public private(set) var level = Level()

  public init(folder: URL, mode: Mode, peserta: Int? = nil, mulai: Date, sumber: any SumberAudio, jam: @escaping () -> Double,
              sambung: @escaping () throws -> any SumberAudio,
              cekTap: @escaping CekTap, kabar: @escaping (String) -> Void) throws {
    penulis = try PenulisRekaman(folder.appending(path: "rekaman.caf"))
    urlCatatan = folder.appending(path: "rekaman.json")
    catatan = CatatanRekaman(mulai: mulai, mode: mode, peserta: peserta)
    try catatan.simpan(urlCatatan)
    self.sumber = sumber; self.sambung = sambung; self.jam = jam; self.cekTap = cekTap; self.kabar = kabar
    pengubah = try PengubahLaju.bilaPerlu(sumber.laju)
    jamAwal = jam(); jamLangkah = jamAwal; dataTerakhir = jamAwal
  }

  public var detik: Double { Double(penulis.frame) / Double(FormatRekaman.laju) }

  private func catat(_ isi: String) throws {
    catatan.kejadian.append(.init(detik: detik, isi: isi)); try catatan.simpan(urlCatatan); kabar(isi)
  }
  /// Peserta bergabung (+1) atau salah tekan (-1). Tidak berlaku kalau jumlahnya ditebak otomatis.
  public func ubahPeserta(_ n: Int) throws {
    guard let lama = catatan.peserta, lama + n >= 1 else { return }
    catatan.peserta = lama + n
    try catat("Jumlah peserta sekarang \(lama + n).")
  }
  private func isiHening(_ d: Double, _ alasan: String) throws {
    guard d > 0.02 else { return }
    let di = detik
    try penulis.tulisHening(frame: Int((d * Double(FormatRekaman.laju)).rounded()))
    catatan.hilang.append(.init(detik: di, durasi: d, alasan: alasan)); try catatan.simpan(urlCatatan)
  }

  public func langkah() throws {
    let t = jam()
    // Program tidak berjalan lama: Mac tidur atau proses dibekukan. Sambungan lama tidak bisa dipercaya.
    if t - jamLangkah > 5, sumber != nil { try putuskan("Mac tidur atau program terhenti", t: t) }
    jamLangkah = t
    guard let s = sumber else { try cobaSambung(t); return }

    try simpanData(s, t)
    if let a = s.perluSambungUlang() { try putuskan(a, t: t); try cobaSambung(t); return }
    if t - dataTerakhir >= 2 { try putuskan("perangkat audio berhenti mengirim data", t: t); try cobaSambung(t); return }
    try pantauSunyi(s)
  }

  @discardableResult
  private func simpanData(_ s: any SumberAudio, _ t: Double) throws -> [Float] {
    let mentah = s.ambil()
    let hilang = s.ambilHilang()
    if hilang > 0 {
      let d = Double(hilang) / s.laju
      catatan.hilang.append(.init(detik: detik, durasi: d, alasan: "perangkat audio melompat"))
      try catat(String(format: "PERINGATAN: %.2f detik audio hilang karena perangkat melompat", d))
    }
    guard !mentah.isEmpty else { return [] }
    dataTerakhir = t
    let x = try pengubah?.ubah(mentah) ?? mentah
    try penulis.tulis(x)
    var ps: Float = 0, pm: Float = 0
    for i in stride(from: 0, to: x.count - 1, by: 2) {
      // Batas setengah langkah Int16: di bawahnya file berisi nol.
      if abs(x[i]) < 1.6e-5 { nolSistem += 1 } else { nolSistem = 0; cekSistemPada = 30 }
      if abs(x[i + 1]) < 1.6e-5 { nolMic += 1 } else {
        if micPernahBersuara, nolMic >= FormatRekaman.laju { micMemotongHening = true }
        micPernahBersuara = true; nolMic = 0; ingatMicPada = micMemotongHening ? 30 : 5
      }
      ps = max(ps, abs(x[i])); pm = max(pm, abs(x[i + 1]))
    }
    let L = Double(FormatRekaman.laju)
    level = Level(sistem: desibel(Double(ps)), mic: desibel(Double(pm)), sistemSunyi: Double(nolSistem) / L, micSunyi: Double(nolMic) / L)
    return mentah
  }

  private func pantauSunyi(_ s: any SumberAudio) throws {
    if level.micSunyi >= ingatMicPada {
      let saran = micMemotongHening ? "Mic ini memotong hening, jadi wajar kalau kamu memang diam. Kalau kamu sedang bicara, cek mic."
        : "Cek mic dan izinnya."
      try catat("PERINGATAN: mic (\(s.namaMic)) sunyi total selama \(Int(level.micSunyi)) detik. \(saran)")
      ingatMicPada = max(30, ingatMicPada * 2)
    }
    if level.sistemSunyi >= cekSistemPada {
      let d = Int(level.sistemSunyi)
      if try cekTap(s.laju, { try simpanData(s, jam()) }) { try catat("Audio sistem hening \(d) detik. Penangkapnya sudah dicek dan masih berfungsi.") }
      else { try catat("PERINGATAN: audio sistem sunyi \(d) detik dan nada uji TIDAK tertangkap. Suara peserta mungkin tidak terekam."); try putuskan("audio sistem tidak tertangkap", t: jam()) }
      cekSistemPada *= 2; jamLangkah = jam()
    }
  }

  private func putuskan(_ alasan: String, t: Double) throws {
    if let s = sumber { let x = s.ambil(); if !x.isEmpty { try penulis.tulis(try pengubah?.ubah(x) ?? x) }; s.berhenti() }
    sumber = nil; pengubah = nil; level.tersambung = false
    alasanPutus = alasan; putusSejak = t; cobaLagi = t
    try catat("PERINGATAN: \(alasan). Menyambung ulang.")
  }

  private func cobaSambung(_ t: Double) throws {
    guard t >= cobaLagi else { return }
    do {
      let baru = try sambung()
      pengubah = try PengubahLaju.bilaPerlu(baru.laju)
      // Jam dinding menentukan panjang bagian yang hilang, jadi waktu di transkrip tetap benar.
      try isiHening((t - jamAwal) - detik, alasanPutus)
      sumber = baru; dataTerakhir = t; jamLangkah = t; level.tersambung = true
      nolSistem = 0; nolMic = 0; ingatMicPada = 5; micPernahBersuara = false; micMemotongHening = false
      try catat("Rekaman berlanjut dengan mic \(baru.namaMic).")
    } catch {
      cobaLagi = t + 1
      if let p = putusSejak, Int(t - p) % 10 == 0 { kabar("PERINGATAN: rekaman masih terputus (\(Int(t - p)) detik): \(error)") }
    }
  }

  public func amankan() throws { try penulis.amankan() }

  public func selesai() throws {
    let t = jam()
    if let s = sumber { try simpanData(s, t); s.berhenti(); let x = s.ambil(); if !x.isEmpty { try penulis.tulis(try pengubah?.ubah(x) ?? x) } }
    else { try isiHening((t - jamAwal) - detik, alasanPutus) }
    sumber = nil
    try penulis.tutup()
    catatan.selesaiNormal = true
    try catatan.simpan(urlCatatan)
  }
}

/// Perangkat dengan laju selain 48 kHz (misalnya headset Bluetooth) diubah sebelum ditulis.
public final class PengubahLaju {
  private let konverter: AVAudioConverter, masuk: AVAudioFormat, keluar: AVAudioFormat
  public static func bilaPerlu(_ laju: Double) throws -> PengubahLaju? {
    laju == Double(FormatRekaman.laju) ? nil : try PengubahLaju(laju)
  }
  init(_ laju: Double) throws {
    guard let m = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: laju, channels: 2, interleaved: true),
      let k = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(FormatRekaman.laju), channels: 2, interleaved: true),
      let c = AVAudioConverter(from: m, to: k) else { throw Galat("laju \(laju) Hz tidak didukung") }
    masuk = m; keluar = k; konverter = c
  }
  public func ubah(_ x: [Float]) throws -> [Float] {
    let n = x.count / 2
    guard n > 0 else { return [] }
    let kap = AVAudioFrameCount(Double(n) * keluar.sampleRate / masuk.sampleRate) + 1024
    guard let a = AVAudioPCMBuffer(pcmFormat: masuk, frameCapacity: AVAudioFrameCount(n)),
      let b = AVAudioPCMBuffer(pcmFormat: keluar, frameCapacity: kap) else { throw Galat("buffer pengubah laju") }
    a.frameLength = AVAudioFrameCount(n)
    x.withUnsafeBufferPointer { a.floatChannelData![0].update(from: $0.baseAddress!, count: n * 2) }
    nonisolated(unsafe) var sudah = false
    nonisolated(unsafe) let sumber = a
    var galat: NSError?
    konverter.convert(to: b, error: &galat) { _, status in
      if sudah { status.pointee = .noDataNow; return nil }
      sudah = true; status.pointee = .haveData; return sumber
    }
    if let galat { throw galat }
    return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength) * 2))
  }
}

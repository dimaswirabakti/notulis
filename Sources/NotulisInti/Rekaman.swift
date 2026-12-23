import AVFoundation
import Accelerate
import Foundation

/// CAF Int16 dua kanal: kiri audio sistem, kanan mic.
/// Ukuran chunk data ditulis -1, yang sah untuk chunk terakhir, sehingga file tetap terbaca kalau program atau Mac mati.
public enum FormatRekaman {
  public static let laju = 48_000
  public static let bytePerFrame = 4

  static func header() -> Data {
    var d = Data()
    func be<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.bigEndian) { d.append(contentsOf: $0) } }
    d.append(contentsOf: "caff".utf8); be(UInt16(1)); be(UInt16(0))
    d.append(contentsOf: "desc".utf8); be(Int64(32)); be(Double(laju).bitPattern)
    d.append(contentsOf: "lpcm".utf8)
    be(UInt32(2)); be(UInt32(bytePerFrame)); be(UInt32(1)); be(UInt32(2)); be(UInt32(16))
    d.append(contentsOf: "data".utf8); be(Int64(-1)); be(UInt32(0))
    return d
  }
}

public final class PenulisRekaman {
  private let file: FileHandle
  public private(set) var frame = 0
  public init(_ url: URL) throws {
    guard FileManager.default.createFile(atPath: url.path, contents: FormatRekaman.header()) else {
      throw Galat("tidak bisa membuat \(url.path)")
    }
    file = try FileHandle(forWritingTo: url)
    try file.seekToEnd()
  }
  /// `x` interleaved [sistem, mic].
  public func tulis(_ x: [Float]) throws {
    guard !x.isEmpty else { return }
    let d = x.map { Int16(max(-32768, min(32767, ($0 * 32767).rounded()))).littleEndian }
    try d.withUnsafeBytes { try file.write(contentsOf: Data($0)) }
    frame += x.count / 2
  }
  public func tulisHening(frame n: Int) throws {
    var sisa = n
    while sisa > 0 {
      let k = min(sisa, FormatRekaman.laju)
      try file.write(contentsOf: Data(count: k * FormatRekaman.bytePerFrame))
      frame += k; sisa -= k
    }
  }
  public func amankan() throws { try file.synchronize() }
  public func tutup() throws { try file.synchronize(); try file.close() }
}

public struct PembacaRekaman: Sendable {
  private let data: Data
  private let awal: Int
  public let frame: Int
  public var durasi: Double { Double(frame) / Double(FormatRekaman.laju) }

  public init(_ url: URL) throws {
    data = try Data(contentsOf: url, options: .alwaysMapped)
    let h = FormatRekaman.header()
    guard data.count >= h.count, data.prefix(h.count) == h else {
      throw Galat("\(url.lastPathComponent) bukan rekaman Notulis atau bagian awalnya rusak")
    }
    awal = h.count
    frame = (data.count - awal) / FormatRekaman.bytePerFrame   // sisa frame yang terpotong diabaikan
  }

  /// Sampel [-1, 1] interleaved [sistem, mic].
  public func baca(_ r: Range<Int>) -> [Float] {
    let r = r.clamped(to: 0..<frame)
    guard !r.isEmpty else { return [] }
    var i16 = [Int16](repeating: 0, count: r.count * 2)
    let mulai = data.startIndex + awal + r.lowerBound * 4
    _ = i16.withUnsafeMutableBytes { data.copyBytes(to: $0, from: mulai..<(mulai + r.count * 4)) }
    var f = [Float](repeating: 0, count: i16.count)
    vDSP.convertElements(of: i16, to: &f)
    return vDSP.multiply(1 / 32768, f)
  }

  /// Satu track pada 16 kHz: tapis lolos rendah lalu ambil tiap sampel ketiga.
  public func track16k(_ s: Sumber) -> [Float] {
    let tapis = Self.tapis, P = tapis.count, D = 3, blok = 48_000 * 10
    var hasil: [Float] = []; hasil.reserveCapacity(frame / D + 1)
    let k = s == .sistem ? 0 : 1
    var m = 0
    while m < frame {
      let n = min(blok, frame - m)
      // Beri konteks separuh tapis di dua sisi supaya batas blok mulus dan waktunya tidak bergeser.
      let a = m - P / 2, b = m + n + P / 2
      let x = baca(max(0, a)..<min(frame, b))
      var satu = [Float](repeating: 0, count: b - a + P)
      let geser = max(0, -a)
      for i in 0..<(x.count / 2) { satu[geser + i] = x[i * 2 + k] }
      let keluar = (n + D - 1) / D
      hasil.append(contentsOf: vDSP.downsample(satu[0..<((keluar - 1) * D + P)], decimationFactor: D, filter: tapis))
      m += n
    }
    return hasil
  }

  static let tapis: [Float] = {
    let n = 95, fc = 7400.0 / 48000.0
    var h = (0..<n).map { i -> Double in
      let t = Double(i - n / 2)
      let sinc = t == 0 ? 2 * fc : sin(2 * .pi * fc * t) / (.pi * t)
      return sinc * (0.42 - 0.5 * cos(2 * .pi * Double(i) / Double(n - 1)) + 0.08 * cos(4 * .pi * Double(i) / Double(n - 1)))
    }
    let j = h.reduce(0, +); h = h.map { $0 / j }
    return h.map(Float.init)
  }()

  /// AAC dua kanal. Hasilnya dibaca ulang; panjang yang tidak cocok dianggap gagal.
  public func kompres(ke url: URL, bitrate: Int = 128_000) throws {
    let sementara = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).sebagian.m4a")
    try? FileManager.default.removeItem(at: sementara)
    do {
      let f = try AVAudioFile(forWriting: sementara, settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: FormatRekaman.laju,
        AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: bitrate])
      var m = 0
      while m < frame {
        let n = min(48_000, frame - m)
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(n)),
          let c = b.floatChannelData else { throw Galat("tidak bisa menyiapkan buffer AAC") }
        let x = baca(m..<(m + n))
        for i in 0..<n { c[0][i] = x[i * 2]; c[1][i] = x[i * 2 + 1] }
        b.frameLength = AVAudioFrameCount(n)
        try f.write(from: b); m += n
      }
    }   // file ditutup di sini
    let cek = try AVAudioFile(forReading: sementara)
    guard abs(Int(cek.length) - frame) <= 4800, cek.fileFormat.channelCount == 2 else {
      throw Galat("audio.m4a tidak lengkap: \(cek.length) dari \(frame) frame")
    }
    _ = try FileManager.default.replaceItemAt(url, withItemAt: sementara)
  }
}

/// Keterangan yang disimpan bersama rekaman sejak detik pertama.
public struct CatatanRekaman: Codable, Sendable {
  public struct Hilang: Codable, Equatable, Sendable {
    public var detik: Double, durasi: Double, alasan: String
    public init(detik: Double, durasi: Double, alasan: String) { self.detik = detik; self.durasi = durasi; self.alasan = alasan }
  }
  public struct Kejadian: Codable, Equatable, Sendable {
    public var detik: Double, isi: String
    public init(detik: Double, isi: String) { self.detik = detik; self.isi = isi }
  }
  public var mulai: Date
  public var mode: Mode
  /// Jumlah orang berbeda di audio sistem sepanjang meeting. nil: ditebak otomatis.
  public var peserta: Int?
  public var hilang: [Hilang] = []
  public var kejadian: [Kejadian] = []
  public var selesaiNormal = false
  public init(mulai: Date, mode: Mode, peserta: Int? = nil) { self.mulai = mulai; self.mode = mode; self.peserta = peserta }

  public static func baca(_ url: URL) throws -> CatatanRekaman {
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
    return try d.decode(Self.self, from: Data(contentsOf: url))
  }
  public func simpan(_ url: URL) throws {
    let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
    try e.encode(self).write(to: url, options: .atomic)
  }
}

import Accelerate
import Foundation

/// Ringkasan rekaman untuk dibaca pemakai setelah meeting.
public struct Kesehatan: Sendable {
  public struct Track: Sendable {
    public var durasi = 0.0, puncak = -120.0, bersuara = 0.0
    public var sunyi: [Rentang] = []   // nol persis
  }
  public var sistem = Track(), mic = Track()
  public var hilang: [CatatanRekaman.Hilang] = []
  public var selesaiNormal = true
  public var pergeseran: Pergeseran?
  public var kejadian: [CatatanRekaman.Kejadian] = []

  public static func ukur(_ r: PembacaRekaman, _ c: CatatanRekaman?) -> Kesehatan {
    var k = Kesehatan(); k.hilang = c?.hilang ?? []; k.selesaiNormal = c?.selesaiNormal ?? false
    k.kejadian = c?.kejadian ?? []
    let L = FormatRekaman.laju, potong = L / 10
    var runtun = [Int?](repeating: nil, count: 2), t = [Track(), Track()]
    // Batas sunyi yang dilaporkan: peserta bisa diam lama, sedangkan mic selalu punya derau.
    let minimal = [10.0, 1.0]
    func tutup(_ s: Int, _ akhir: Int) {
      if let a = runtun[s], Double(akhir - a) / Double(L) >= minimal[s] { t[s].sunyi.append(Rentang(Double(a) / Double(L), Double(akhir) / Double(L))) }
      runtun[s] = nil
    }
    for blok in stride(from: 0, to: r.frame, by: L * 10) {
      let x = r.baca(blok..<min(r.frame, blok + L * 10)), n = x.count / 2
      for m in stride(from: 0, to: n, by: potong) {
        let j = min(potong, n - m)
        for s in 0..<2 {
          var p: Float = 0, e: Float = 0
          x.withUnsafeBufferPointer { b in
            vDSP_maxmgv(b.baseAddress! + m * 2 + s, 2, &p, vDSP_Length(j)); vDSP_rmsqv(b.baseAddress! + m * 2 + s, 2, &e, vDSP_Length(j))
          }
          t[s].puncak = max(t[s].puncak, desibel(Double(p)))
          if desibel(Double(e)) > -50 { t[s].bersuara += Double(j) / Double(L) }
          if p == 0 { if runtun[s] == nil { runtun[s] = blok + m } } else { tutup(s, blok + m) }
        }
      }
    }
    for s in 0..<2 { tutup(s, r.frame); t[s].durasi = r.durasi }
    k.sistem = t[0]; k.mic = t[1]
    return k
  }

  public func laporan(mode: Mode) -> String {
    func daftar(_ r: [Rentang]) -> String {
      guard r.count > 5, let p = r.max(by: { $0.durasi < $1.durasi }) else {
        return r.isEmpty ? "tidak ada" : r.map { "\(waktu($0.mulai))–\(waktu($0.akhir))" }.joined(separator: ", ")
      }
      return "\(r.count) kali, total \(waktu(r.reduce(0) { $0 + $1.durasi })), terpanjang \(Int(p.durasi.rounded())) detik di \(waktu(p.mulai))"
    }
    var b = ["Kesehatan rekaman"]
    for (nama, t) in [("Audio sistem", sistem), ("Mic", mic)] {
      b.append("  \(nama): \(waktu(t.durasi)), bersuara \(waktu(t.bersuara)), puncak \(Int(t.puncak)) dBFS, sunyi total: \(daftar(t.sunyi))")
      if t.puncak <= -90 { b.append("  PERINGATAN: \(nama.lowercased()) tidak berisi suara sama sekali.") }
    }
    if mic.sunyi.count > 5 { b.append("    Mic sering sunyi total. Ini wajar untuk headset yang memotong hening, tetapi awal kata bisa ikut terpotong.") }
    let h = hilang.reduce(0) { $0 + $1.durasi }
    b.append("  Bagian hilang: " + (hilang.isEmpty ? "tidak ada" : String(format: "%d kali, total %.1f detik", hilang.count, h)))
    for x in hilang.prefix(10) { b.append(String(format: "    [%@] %.1f detik: %@", waktu(x.detik), x.durasi, x.alasan)) }
    if !selesaiNormal { b.append("  Rekaman tidak ditutup normal. Sampai beberapa detik terakhir bisa hilang.") }
    if let p = pergeseran {
      b.append(String(format: "  Pergeseran waktu: awal %.0f ms, akhir %.0f ms, berubah %+.1f ms (%d titik ukur)", p.awal, p.akhir, p.akhir - p.awal, p.titik))
      if abs(p.akhir - p.awal) > 100 { b.append("  PERINGATAN: kedua track bergeser lebih dari 100 ms.") }
    } else {
      b.append("  Pergeseran waktu: tidak terukur" + (mode == .earphone ? " (mic tidak mendengar peserta di mode earphone)" : ", suara peserta tidak cukup terdengar di mic"))
    }
    return b.joined(separator: "\n")
  }
}

/// Keterlambatan mic terhadap audio sistem, diukur dari suara speaker yang tertangkap mic.
public struct Pergeseran: Sendable, Equatable {
  public var awal: Double, akhir: Double, titik: Int   // milidetik

  public static func ukur(sistem: [Float], mic: [Float], laju: Int = 16_000, titikMaks: Int = 60) -> Pergeseran? {
    let n = laju * 10, N = 1 << 18
    guard min(sistem.count, mic.count) >= n else { return nil }
    let jumlah = min(sistem.count, mic.count) / n
    let langkah = max(1, jumlah / titikMaks)
    var h: [(t: Double, ms: Double)] = []
    for j in stride(from: 0, to: jumlah, by: langkah) {
      let r = j * n..<(j * n + n)
      let a = Array(sistem[r])
      guard vDSP.rootMeanSquare(a) > 1e-3 else { continue }
      if let ms = korelasi(a, Array(mic[r]), N, laju) { h.append((Double(j * n) / Double(laju), ms)) }
    }
    guard h.count >= 3 else { return nil }
    let med = h.map(\.ms).sorted()[h.count / 2]
    let ok = h.filter { abs($0.ms - med) < 150 }
    guard ok.count >= 3, ok.count * 2 > h.count else { return nil }
    let k = min(5, max(1, ok.count / 3))
    func tengah(_ x: ArraySlice<(t: Double, ms: Double)>) -> Double { let s = x.map(\.ms).sorted(); return s[s.count / 2] }
    return Pergeseran(awal: tengah(ok.prefix(k)), akhir: tengah(ok.suffix(k)), titik: ok.count)
  }

  /// GCC-PHAT pada 300–6000 Hz, keterlambatan -100 sampai +400 ms.
  private static func korelasi(_ a: [Float], _ b: [Float], _ N: Int, _ laju: Int) -> Double? {
    func maju(_ x: [Float]) -> ([Float], [Float]) {
      var re = x + [Float](repeating: 0, count: N - x.count), im = [Float](repeating: 0, count: N)
      re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
        var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
        fftZip(&s, N, Int32(FFT_FORWARD))
      } }
      return (re, im)
    }
    let (ar, ai) = maju(a), (br, bi) = maju(b)
    var gr = [Float](repeating: 0, count: N), gi = gr
    let lo = 300 * N / laju, hi = 6000 * N / laju
    for k in lo..<hi {
      let re = br[k] * ar[k] + bi[k] * ai[k], im = bi[k] * ar[k] - br[k] * ai[k]
      let m = (re * re + im * im).squareRoot() + 1e-12
      gr[k] = re / m; gi[k] = im / m; gr[N - k] = re / m; gi[N - k] = -im / m
    }
    gr.withUnsafeMutableBufferPointer { r in gi.withUnsafeMutableBufferPointer { i in
      var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
      fftZip(&s, N, Int32(FFT_INVERSE))
    } }
    let l0 = laju / 10, l1 = laju * 4 / 10
    let w = (gr[(N - l0)...] + gr[..<l1]).map { abs($0) }
    guard let p = w.indices.max(by: { w[$0] < w[$1] }) else { return nil }
    guard w[p] / (w.sorted()[w.count / 2] + 1e-12) > 12 else { return nil }
    return Double(p - l0) / Double(laju) * 1000
  }
  private static func fftZip(_ s: inout DSPSplitComplex, _ N: Int, _ arah: Int32) {
    let l = vDSP_Length(N.trailingZeroBitCount)
    vDSP_fft_zip(Self.susunan.s, &s, 1, l, FFTDirection(arah))
  }
  private struct Susunan: @unchecked Sendable { let s: FFTSetup }   // hanya dibaca setelah dibuat
  private static let susunan = Susunan(s: vDSP_create_fftsetup(18, FFTRadix(kFFTRadix2))!)
}

public func waktu(_ d: Double) -> String {
  let t = Int(max(0, d)); return String(format: "%02d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
}

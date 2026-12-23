import Accelerate
import Foundation

/// Tingkat suara per 20 ms.
public struct Selubung: Sendable {
  public static let langkah = 0.02
  public let rms: [Float]
  public init(_ x: [Float], laju: Int = 16_000) {
    let n = Int(Double(laju) * Self.langkah)
    rms = stride(from: 0, to: x.count, by: n).map { a in vDSP.rootMeanSquare(x[a..<min(x.count, a + n)]) }
  }
  public init(rms: [Float]) { self.rms = rms }
  /// dBFS rata-rata daya pada rentang.
  public func tingkat(_ mulai: Double, _ akhir: Double) -> Double {
    let a = max(0, Int(mulai / Self.langkah)), b = min(rms.count, max(a + 1, Int((akhir / Self.langkah).rounded(.up))))
    guard a < b else { return -120 }
    return desibel(Double((rms[a..<b].reduce(0) { $0 + $1 * $1 } / Float(b - a)).squareRoot()))
  }
}

extension Selubung {
  /// Bagian paling keras pada rentang, dBFS.
  public func puncak(_ mulai: Double, _ akhir: Double) -> Double {
    let a = max(0, Int(mulai / Self.langkah)), b = min(rms.count, max(a + 1, Int((akhir / Self.langkah).rounded(.up))))
    return a < b ? desibel(Double(rms[a..<b].max() ?? 0)) : -120
  }
  /// Di bawah batas ini tidak ada suara yang bisa berupa ucapan: sedikit di atas derau ruangan, paling tinggi -50 dBFS.
  public var batasHening: Double {
    let r = rms.filter { $0 > 0 }.sorted()
    guard !r.isEmpty else { return -65 }
    return min(-50, max(-65, desibel(Double(r[r.count / 10])) + 6))
  }
}

/// Teks yang dikarang Whisper di bagian tanpa ucapan, misalnya "Terima kasih telah menonton".
public enum Karangan {
  /// Dibuang hanya kalau pengenal pembicara tidak mendengar siapa pun DAN audionya hening. Kalau cuma salah satu, diberi `(?)`.
  public static func saring(_ kata: [Kata], _ giliran: [Giliran], _ s: Selubung) -> (kata: [Kata], dibuang: Int) {
    let g = giliran.sorted { $0.mulai < $1.mulai }, batas = s.batasHening
    let terpanjang = g.map { $0.akhir - $0.mulai }.max() ?? 0
    var h: [Kata] = [], dibuang = 0, awal = 0
    for var k in kata.sorted(by: { $0.mulai < $1.mulai }) {
      while awal < g.count, g[awal].mulai < k.mulai - terpanjang - 1 { awal += 1 }
      var ada = false, i = awal
      while i < g.count, g[i].mulai <= k.akhir + 0.3 { if g[i].akhir >= k.mulai - 0.3 { ada = true; break }; i += 1 }
      if !ada {
        if s.puncak(k.mulai - 0.1, k.akhir + 0.1) < batas { dibuang += 1; continue }
        k.ragu = true
      }
      h.append(k)
    }
    return (h, dibuang)
  }
}

/// Sisa ucapan peserta yang masih terbaca di track mic setelah gema dihapus.
public enum Duplikat {
  public struct Hasil: Sendable { public var kata: [Kata]; public var dibuang: [Kata] }

  public static func mirip(_ a: String, _ b: String) -> Bool {
    let a = Array(baku(a)), b = Array(baku(b))
    if a.isEmpty || b.isEmpty { return false }
    if a == b { return true }
    let n = max(a.count, b.count)
    guard min(a.count, b.count) > 3 else { return false }
    var d = Array(0...b.count)
    for i in 1...a.count {
      var kiriAtas = d[0]; d[0] = i
      for j in 1...b.count { let s = d[j]; d[j] = min(d[j] + 1, d[j - 1] + 1, kiriAtas + (a[i - 1] == b[j - 1] ? 0 : 1)); kiriAtas = s }
    }
    return Double(d[b.count]) / Double(n) <= 0.25
  }

  /// Kata mic dibuang hanya kalau kata dan waktunya cocok dengan track sistem DAN suaranya nyaris habis setelah gema dihapus.
  /// Kalau hanya salah satu syarat terpenuhi, kata dipertahankan dan diberi `(?)`.
  public static func buang(mic: [Kata], sistem: [Kata], asli: Selubung, bersih: Selubung, ambang: Ambang) -> Hasil {
    let s = sistem.sorted { $0.mulai < $1.mulai }
    var tersisa: [Kata] = [], dibuang: [Kata] = [], awal = 0
    for var k in mic.sorted(by: { $0.mulai < $1.mulai }) {
      // Kata panjang bisa mulai jauh lebih awal, jadi batas bawahnya longgar.
      while awal < s.count, s[awal].mulai < k.mulai - 10 { awal += 1 }
      var cocok = false, i = awal
      while i < s.count, s[i].mulai <= k.mulai + ambang.selisihDuplikat {
        if abs(s[i].mulai - k.mulai) <= ambang.selisihDuplikat || abs(s[i].akhir - k.akhir) <= ambang.selisihDuplikat, mirip(s[i].teks, k.teks) { cocok = true; break }
        i += 1
      }
      let lemah = asli.tingkat(k.mulai, k.akhir) - bersih.tingkat(k.mulai, k.akhir) >= ambang.redamanGema
      if cocok && lemah { dibuang.append(k); continue }
      if cocok || lemah { k.ragu = true }
      tersisa.append(k)
    }
    return Hasil(kata: tersisa, dibuang: dibuang)
  }
}

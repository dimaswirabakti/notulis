import Foundation

public struct Galat: Error, CustomStringConvertible, Sendable {
  public let description: String
  public init(_ d: String) { description = d }
}

public enum Mode: String, Codable, Sendable {
  case speaker, earphone
  public var keterangan: String {
    switch self {
    case .speaker: "tanpa earphone (gema dihapus dari mic)"
    case .earphone: "earphone (penghapusan gema dilewati)"
    }
  }
}

public enum Sumber: String, Codable, Sendable { case sistem, mic }

public struct Rentang: Codable, Equatable, Sendable {
  public var mulai: Double, akhir: Double
  public init(_ mulai: Double, _ akhir: Double) { self.mulai = mulai; self.akhir = akhir }
  public var durasi: Double { akhir - mulai }
}

public struct Kata: Codable, Equatable, Sendable {
  public var teks: String, mulai: Double, akhir: Double, yakin: Double
  public var ragu: Bool
  public init(_ teks: String, _ mulai: Double, _ akhir: Double, yakin: Double = 1, ragu: Bool = false) {
    self.teks = teks; self.mulai = mulai; self.akhir = akhir; self.yakin = yakin; self.ragu = ragu
  }
  public var tengah: Double { (mulai + akhir) / 2 }
}

public struct Giliran: Codable, Equatable, Sendable {
  public var pembicara: Int, mulai: Double, akhir: Double
  public init(_ pembicara: Int, _ mulai: Double, _ akhir: Double) {
    self.pembicara = pembicara; self.mulai = mulai; self.akhir = akhir
  }
  /// Untuk track yang pasti berisi satu orang: semua label disatukan dan giliran yang bertumpuk digabung.
  public static func satuOrang(_ g: [Giliran]) -> [Giliran] {
    g.sorted { $0.mulai < $1.mulai }.reduce(into: []) { h, x in
      if let t = h.last, x.mulai <= t.akhir { h[h.count - 1].akhir = max(t.akhir, x.akhir) } else { h.append(Giliran(0, x.mulai, x.akhir)) }
    }
  }
}

/// Pembicara unik: track sistem dan mic selalu dianggap orang berbeda.
public struct IdPembicara: Hashable, Codable, Sendable {
  public var sumber: Sumber, nomor: Int
  public init(_ sumber: Sumber, _ nomor: Int) { self.sumber = sumber; self.nomor = nomor }
}

public struct Segmen: Equatable, Sendable {
  public var pembicara: IdPembicara?   // nil: keterangan program, bukan ucapan
  public var kata: [Kata]
  public init(pembicara: IdPembicara?, kata: [Kata]) { self.pembicara = pembicara; self.kata = kata }
  public var mulai: Double { kata.first?.mulai ?? 0 }
  public var akhir: Double { kata.map(\.akhir).max() ?? mulai }
  /// Teks dengan `(?)` di belakang tiap deretan kata yang meragukan.
  public var teks: String {
    var keluar: [String] = []
    for (i, k) in kata.enumerated() {
      keluar.append(k.teks)
      if k.ragu, i + 1 == kata.count || !kata[i + 1].ragu { keluar.append("(?)") }
    }
    return keluar.joined(separator: " ")
  }
}

/// Bentuk baku untuk membandingkan kata: huruf kecil, hanya huruf dan angka.
public func baku(_ s: String) -> String {
  String(String.UnicodeScalarView(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
}

public func desibel(_ x: Double) -> Double { x > 0 ? max(-120, 20 * log10(x)) : -120 }

/// Ambang dipilih dari simulasi, lihat docs/PROGRESS.md.
public struct Ambang: Codable, Sendable {
  /// Kata dengan keyakinan di bawah ini diberi `(?)`.
  public var kataRagu = 0.7
  /// Peredaman gema (dB, mic asli dibanding mic bersih) mulai dianggap "sangat lemah".
  public var redamanGema = 15.0
  /// Selisih waktu maksimum kata mic dan kata sistem yang dianggap sama.
  public var selisihDuplikat = 0.7
  /// Suara tanpa teks yang lebih panjang dari ini ditandai.
  public var tanpaTeks = 1.5
  /// Orang kedua yang tertutup selama ini tanpa satu kata pun ditandai.
  public var tertutup = 1.0
  public var jedaSegmen = 0.8
  public init() {}
}

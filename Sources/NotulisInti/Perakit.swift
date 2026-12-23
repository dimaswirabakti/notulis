import Foundation

/// Menggabungkan kata dan giliran bicara dari dua track menjadi satu urutan segmen.
public enum Perakit {
  /// Whisper memecah kata ulang menjadi "seolah" dan "-olah".
  public static func satukanKataUlang(_ kata: [Kata]) -> [Kata] {
    var h: [Kata] = []
    for k in kata {
      if let l = h.last, k.teks.first == "-", k.teks.dropFirst().first?.isLetter == true, l.teks.last?.isLetter == true, k.mulai - l.akhir < 0.5 {
        h[h.count - 1] = Kata(l.teks + k.teks, l.mulai, max(l.akhir, k.akhir), yakin: min(l.yakin, k.yakin), ragu: l.ragu || k.ragu)
      } else { h.append(k) }
    }
    return h
  }

  /// Pembicara tiap kata. Kata di wilayah tumpang tindih diberi `(?)` karena satu suara bisa menutupi yang lain.
  static func beriPembicara(_ kata: [Kata], _ giliran: [Giliran]) -> [(Kata, Int)] {
    guard !giliran.isEmpty else { return kata.map { ($0, 0) } }
    let g = giliran.sorted { $0.mulai < $1.mulai }
    var sebelum: Int?, hasil: [(Kata, Int)] = [], awal = 0
    let terpanjang = g.map { $0.akhir - $0.mulai }.max() ?? 0
    for var k in kata {
      let t = k.tengah
      while awal < g.count, g[awal].mulai < t - terpanjang - 1 { awal += 1 }
      var aktif: [Giliran] = [], i = awal
      while i < g.count, g[i].mulai <= t { if g[i].akhir >= t { aktif.append(g[i]) }; i += 1 }
      let p: Int
      if Set(aktif.map(\.pembicara)).count > 1 {
        k.ragu = true
        p = aktif.first { $0.pembicara == sebelum }?.pembicara ?? aktif.max { $0.akhir - $0.mulai < $1.akhir - $1.mulai }!.pembicara
      } else if let a = aktif.first { p = a.pembicara }
      else { p = g.min { jarak($0, t) < jarak($1, t) }!.pembicara }
      sebelum = p; hasil.append((k, p))
    }
    // Satu kata pendek yang terjepit di antara pembicara yang sama hampir selalu salah batas.
    for i in hasil.indices.dropFirst().dropLast() where hasil[i - 1].1 == hasil[i + 1].1 && hasil[i].1 != hasil[i - 1].1 {
      let k = hasil[i].0
      if k.akhir - k.mulai < 0.4, k.mulai - hasil[i - 1].0.akhir < 0.2, hasil[i + 1].0.mulai - k.akhir < 0.2 { hasil[i].1 = hasil[i - 1].1 }
    }
    return hasil
  }
  private static func jarak(_ g: Giliran, _ t: Double) -> Double { max(0, g.mulai - t, t - g.akhir) }

  static func segmen(_ kata: [Kata], _ giliran: [Giliran], _ sumber: Sumber, _ a: Ambang) -> [Segmen] {
    var h: [Segmen] = []
    for (k, p) in beriPembicara(kata, giliran) {
      let id = IdPembicara(sumber, p)
      if let s = h.last, s.pembicara == id, let lalu = s.kata.last, k.mulai - lalu.akhir <= a.jedaSegmen,
        !(lalu.teks.last.map { ".?!".contains($0) } ?? false) { h[h.count - 1].kata.append(k) }
      else { h.append(Segmen(pembicara: id, kata: [k])) }
    }
    return h
  }

  /// Bagian yang terdengar seperti ucapan tetapi tidak menghasilkan kata.
  public static func tanpaTeks(_ giliran: [Giliran], _ kata: [Kata], minimal: Double) -> [Rentang] {
    var h: [Rentang] = []
    var bicara: [Rentang] = []
    for g in giliran.sorted(by: { $0.mulai < $1.mulai }) {
      if let l = bicara.last, g.mulai <= l.akhir + 0.3 { bicara[bicara.count - 1].akhir = max(l.akhir, g.akhir) } else { bicara.append(Rentang(g.mulai, g.akhir)) }
    }
    let k = kata.sorted { $0.mulai < $1.mulai }
    var i = 0
    for b in bicara {
      var t = b.mulai
      while i < k.count, k[i].akhir < b.mulai { i += 1 }
      var j = i
      while j < k.count, k[j].mulai < b.akhir {
        if k[j].mulai - 0.3 - t >= minimal { h.append(Rentang(t, k[j].mulai - 0.3)) }
        // Whisper kadang meregangkan satu kata beberapa detik dan menutupi ucapan yang tidak ditulisnya.
        t = max(t, min(k[j].akhir, k[j].mulai + 1.2) + 0.3); j += 1
      }
      if b.akhir - t >= minimal { h.append(Rentang(t, b.akhir)) }
    }
    return h
  }

  /// Orang kedua yang bicara bersamaan di track yang sama tetapi tidak mendapat satu kata pun.
  /// Whisper hanya menulis satu suara, jadi tanpa penanda ucapannya hilang diam-diam.
  static func tertutup(_ kata: [Kata], _ giliran: [Giliran], _ sumber: Sumber, minimal: Double) -> [Segmen] {
    let milik = Dictionary(grouping: beriPembicara(kata, giliran), by: \.1).mapValues { $0.map(\.0) }
    var h: [Segmen] = []
    for (p, g) in Dictionary(grouping: giliran, by: \.pembicara) {
      let lain = giliran.filter { $0.pembicara != p }
      for r in tanpaTeks(g, milik[p] ?? [], minimal: minimal) {
        // Hanya bagian yang benar-benar bertumpuk; sisanya urusan `tanpaTeks` untuk seluruh track.
        let tumpuk = lain.reduce(0) { $0 + max(0, min($1.akhir, r.akhir) - max($1.mulai, r.mulai)) }
        guard tumpuk >= minimal, kata.contains(where: { $0.mulai < r.akhir && $0.akhir > r.mulai }) else { continue }
        h.append(Segmen(pembicara: IdPembicara(sumber, p), kata: [Kata("[bicara bersamaan, tidak tertranskrip]", r.mulai, r.akhir, ragu: true)]))
      }
    }
    return h
  }

  public static func gabung(sistem: (kata: [Kata], giliran: [Giliran]), mic: (kata: [Kata], giliran: [Giliran]),
                            kosong: [Rentang] = [], hilang: [CatatanRekaman.Hilang] = [], ambang: Ambang,
                            abaikan: (Rentang) -> Bool = { _ in false }) -> [Segmen] {
    var h = segmen(sistem.kata, sistem.giliran, .sistem, ambang) + segmen(mic.kata, mic.giliran, .mic, ambang)
    h += tertutup(sistem.kata, sistem.giliran, .sistem, minimal: ambang.tertutup)
    h += tertutup(mic.kata, mic.giliran, .mic, minimal: ambang.tertutup).filter { !abaikan(Rentang($0.mulai, $0.akhir)) }
    h += kosong.map { Segmen(pembicara: nil, kata: [Kata("[ucapan tidak tertranskrip]", $0.mulai, $0.akhir, ragu: true)]) }
    h += hilang.map { Segmen(pembicara: nil, kata: [Kata("[rekaman terputus: \($0.alasan)]", $0.detik, $0.detik + $0.durasi)]) }
    return h.enumerated().sorted { ($0.element.mulai, $0.offset) < ($1.element.mulai, $1.offset) }.map(\.element)
  }
}

public enum Nama {
  /// Nama dari perkenalan diri yang jelas, atau nil.
  static func dariPerkenalan(_ s: Segmen) -> String? {
    let k = s.kata
    let b = k.map { baku($0.teks) }
    func akhirKalimat(_ i: Int) -> Bool { k[i].teks.last.map { ".?!,;:".contains($0) } ?? false }
    for i in b.indices {
      var j: Int?
      let sebelum = i > 0 ? b[i - 1] : "", sebelum2 = i > 1 ? b[i - 2] : ""
      if b[i] == "nama", i + 1 < b.count, ["saya", "aku", "gue", "gua"].contains(b[i + 1]), !akhirKalimat(i), !(k[i + 1].teks.last.map { ".?!".contains($0) } ?? false) {
        // "dia bilang nama saya Budi", "kalau nama saya Budi": bukan perkenalan yang jelas.
        if !tolakSebelum.contains(sebelum), !tolakSebelum.contains(sebelum2) { j = i + 2 }
      } else if b[i] == "perkenalkan", i + 1 < b.count, b[i + 1] == "saya" { j = i + 2 }
      else if b[i] == "my", i + 2 < b.count, b[i + 1] == "name", b[i + 2] == "is", !tolakSebelum.contains(sebelum) { j = i + 3 }
      else if b[i] == "my", i + 1 < b.count, b[i + 1] == "names", !tolakSebelum.contains(sebelum) { j = i + 2 }
      guard var m = j else { continue }
      if m < b.count, ["adalah", "itu", "yaitu"].contains(b[m]) { m += 1 }
      var nama: [String] = []
      while m < k.count, nama.count < 3 {
        let bersih = k[m].teks.trimmingCharacters(in: .punctuationCharacters)
        guard let c = bersih.first, c.isUppercase, !bukanNama.contains(b[m]), bersih.count > 1 else { break }
        if k[m].ragu { return nil }   // nama yang salah lebih buruk daripada tanpa nama
        nama.append(bersih)
        if akhirKalimat(m) { break }
        m += 1
      }
      if !nama.isEmpty { return nama.joined(separator: " ") }
    }
    return nil
  }
  private static let tolakSebelum: Set<String> = ["bilang", "katanya", "kata", "kalau", "kalo", "jika", "misalnya", "seandainya", "bukan", "said", "says", "if"]
  private static let bukanNama: Set<String> = ["saya", "aku", "dari", "di", "dan", "yang", "sudah", "belum", "tidak", "bukan", "juga", "akan", "from", "and", "i", "im", "the", "tadi", "ini", "itu", "sebagai", "di sini", "setuju", "mau", "ingin", "masih"]

  /// Label tiap pembicara menurut urutan pertama bicara. Nama dipakai hanya kalau tidak ada pertentangan.
  public static func label(_ segmen: [Segmen]) -> [IdPembicara: String] {
    var urut: [IdPembicara] = [], klaim: [IdPembicara: Set<String>] = [:]
    for s in segmen {
      guard let p = s.pembicara else { continue }
      if !urut.contains(p) { urut.append(p) }
      if let n = dariPerkenalan(s) { klaim[p, default: []].insert(n) }
    }
    var label: [IdPembicara: String] = [:]
    for (i, p) in urut.enumerated() { label[p] = "Pembicara \(i + 1)" }
    for (p, n) in klaim where n.count == 1 {
      let nama = n.first!
      let lain = klaim.contains { $0.key != p && $0.value.contains { $0.lowercased() == nama.lowercased() } }
      if !lain { label[p] = nama }
    }
    return label
  }
}

public enum Transkrip {
  public static func tulis(_ segmen: [Segmen], berlabel: Bool, mulai: Date, durasi: Double, mode: Mode, zona: TimeZone = .current) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "id_ID"); f.timeZone = zona; f.dateFormat = "d MMMM yyyy"
    let j = DateFormatter(); j.locale = Locale(identifier: "en_US_POSIX"); j.timeZone = zona; j.dateFormat = "HH:mm"
    var b = ["# Transkrip meeting", "", "- Tanggal: \(f.string(from: mulai))", "- Jam mulai: \(j.string(from: mulai))",
             "- Durasi: \(waktu(durasi))", "- Mode: \(mode.keterangan)", "",
             "Transkrip otomatis dan bisa salah. Tanda (?) berarti bagian itu meragukan; cocokkan dengan audio.", ""]
    let label = berlabel ? Nama.label(segmen) : [:]
    for s in segmen {
      // Detik dibulatkan ke bawah untuk mulai dan ke atas untuk akhir, supaya ucapan selalu ada di dalam rentang.
      let a = s.mulai.rounded(.down), z = max(a + 1, s.akhir.rounded(.up))
      let nama = berlabel ? s.pembicara.flatMap { label[$0] }.map { "\($0): " } ?? "" : ""
      b.append("[\(waktu(a)) – \(waktu(z)) | \(Int(z - a)) dtk] \(nama)\(s.teks)  ")
    }
    if segmen.isEmpty { b.append("(Tidak ada ucapan yang terdeteksi.)") }
    return b.joined(separator: "\n") + "\n"
  }
}

public enum Pemotong {
  /// Potongan paling panjang 28 detik, dipotong di titik paling pelan. Seluruh sampel tercakup tanpa celah.
  public static func potong(_ x: [Float], laju: Int = 16_000, maks: Double = 28, min minimal: Double = 14) -> [Range<Int>] {
    let s = Selubung(x, laju: laju), n = Int(Double(laju) * Selubung.langkah)
    var h: [Range<Int>] = [], a = 0
    while x.count - a > Int(maks * Double(laju)) {
      let i0 = (a + Int(minimal * Double(laju))) / n, i1 = (a + Int(maks * Double(laju))) / n
      // Rata-rata 300 ms supaya titik potong jatuh di jeda, bukan di konsonan.
      let w = 15
      var terbaik = i1 - w, nilai = Float.infinity
      for i in i0..<(i1 - w) { let e = s.rms[i..<min(s.rms.count, i + w)].reduce(0, +); if e <= nilai { nilai = e; terbaik = i } }
      let p = (terbaik + w / 2) * n
      h.append(a..<p); a = p
    }
    if a < x.count { h.append(a..<x.count) }
    return h
  }
}

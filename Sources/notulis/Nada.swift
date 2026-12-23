import AVFoundation
import NotulisInti

/// Nada uji 1 kHz pada -100 dBFS. Tap menangkapnya sebelum volume Mac diterapkan, jadi tetap terbaca saat volume 0 atau mute,
/// sedangkan di speaker jauh di bawah derau ruangan.
enum Nada {
  static let frekuensi = 1000.0, tingkat = -100.0

  static func putar<T>(_ selama: () throws -> T) throws -> T {
    let mesin = AVAudioEngine(), f = mesin.outputNode.outputFormat(forBus: 0)
    guard f.sampleRate > 0, let mono = AVAudioFormat(standardFormatWithSampleRate: f.sampleRate, channels: 1) else { throw Galat("output audio tidak tersedia") }
    let langkah = 2 * Double.pi * frekuensi / f.sampleRate, a = Float(pow(10, tingkat / 20))
    var fase = 0.0
    let node = AVAudioSourceNode(format: mono) { _, _, n, abl in
      for b in UnsafeMutableAudioBufferListPointer(abl) {
        guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
        for i in 0..<Int(n) { p[i] = a * Float(sin(fase)); fase += langkah; if fase > 2 * .pi { fase -= 2 * .pi } }
      }
      return noErr
    }
    mesin.attach(node); mesin.connect(node, to: mesin.mainMixerNode, format: mono)
    try mesin.start(); defer { mesin.stop() }
    return try selama()
  }

  static func terbaca(_ sistem: [Float], laju: Double) -> Double {
    guard sistem.count > 100 else { return -120 }
    var re = 0.0, im = 0.0, jumlah = 0.0
    for (i, v) in sistem.enumerated() {
      let w = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(sistem.count)), s = 2 * .pi * frekuensi * Double(i) / laju
      re += Double(v) * w * cos(s); im += Double(v) * w * sin(s); jumlah += w
    }
    return desibel(2 * (re * re + im * im).squareRoot() / jumlah)
  }

  /// Tap tanpa izin menghasilkan nol persis tanpa error. Sinyal apa pun selain nol membuktikan tap hidup;
  /// kalau hening, nada uji diputar. `ambil` mengembalikan frame baru, interleaved [sistem, mic].
  static func tapHidup(laju: Double, ambil: () throws -> [Float]) throws -> Bool {
    func sistem() throws -> [Float] { let x = try ambil(); return stride(from: 0, to: x.count, by: 2).map { x[$0] } }
    _ = try sistem(); Thread.sleep(forTimeInterval: 0.4)
    if try sistem().contains(where: { $0 != 0 }) { return true }
    return try putar {
      Thread.sleep(forTimeInterval: 0.6); _ = try sistem(); Thread.sleep(forTimeInterval: 0.5)
      return terbaca(try sistem(), laju: laju) > tingkat - 6
    }
  }
}

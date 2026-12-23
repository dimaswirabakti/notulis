import CoreAudio
import Foundation
import NotulisInti
import Synchronization

private func cek(_ s: OSStatus, _ apa: String) throws {
  guard s == noErr else { throw Galat("\(apa) gagal (kode Core Audio \(s))") }
}
private func alamat(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
  AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
private func baca<T>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ awal: T) throws -> T {
  var a = alamat(sel), n = UInt32(MemoryLayout<T>.size), v = awal
  try withUnsafeMutablePointer(to: &v) { try cek(AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0), "membaca properti perangkat") }
  return v
}

enum Perangkat {
  static func bawaan(_ sel: AudioObjectPropertySelector) -> AudioObjectID {
    (try? baca(AudioObjectID(kAudioObjectSystemObject), sel, AudioObjectID(0))) ?? 0
  }
  static var mic: AudioObjectID { bawaan(kAudioHardwarePropertyDefaultInputDevice) }
  static var output: AudioObjectID { bawaan(kAudioHardwarePropertyDefaultOutputDevice) }
  static func teks(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) throws -> String { try baca(id, sel, "" as CFString) as String }
  static func nama(_ id: AudioObjectID) -> String { (try? teks(id, kAudioObjectPropertyName)) ?? "tidak dikenal" }
  static func laju(_ id: AudioObjectID) throws -> Double { try baca(id, kAudioDevicePropertyNominalSampleRate, 0.0) }
  static func kanalInput(_ id: AudioObjectID) throws -> [Int] {
    var a = alamat(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput), n: UInt32 = 0
    try cek(AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n), "membaca susunan kanal")
    let p = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16); defer { p.deallocate() }
    try cek(AudioObjectGetPropertyData(id, &a, 0, nil, &n, p), "membaca susunan kanal")
    return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self)).map { Int($0.mNumberChannels) }
  }
}

/// Mic dan tap audio sistem dalam satu perangkat gabungan. Satu callback mengisi keduanya,
/// jadi frame ke-n di dua track berasal dari saat yang sama; macOS menyamakan jam tap dengan jam mic.
final class Penangkap: SumberAudio, @unchecked Sendable {
  // @unchecked: ring hanya punya satu penulis (callback audio) dan satu pembaca, dijaga dua Atomic.
  let laju: Double, namaMic: String
  private let mic: AudioObjectID, kanalMic: Int
  private var tap = AudioObjectID(0), gabungan = AudioObjectID(0), proc: AudioDeviceIOProcID?
  private let kapasitas = 48_000 * 20
  private let ring: UnsafeMutablePointer<Float>
  private let tulis = Atomic<Int>(0), bacaan = Atomic<Int>(0), hilang = Atomic<Int>(0)
  private var sampelBerikut = -1.0, hutang = 0   // hanya disentuh callback

  /// `tanpaMic` hanya untuk menguji sambungan perangkat tanpa merekam mic.
  init(tanpaMic: Bool = false) throws {
    mic = Perangkat.mic
    let utama = tanpaMic ? Perangkat.output : mic
    guard utama != 0 else { throw Galat("tidak ada mikrofon") }
    namaMic = tanpaMic ? "(uji tanpa mic)" : Perangkat.nama(mic)
    kanalMic = tanpaMic ? 0 : try Perangkat.kanalInput(mic).reduce(0, +)
    guard tanpaMic || kanalMic > 0 else { throw Galat("\(namaMic) tidak punya kanal input") }
    ring = .allocate(capacity: kapasitas * 2); ring.initialize(repeating: 0, count: kapasitas * 2)
    var lajuNyata = 0.0
    do {
      let d = CATapDescription(monoGlobalTapButExcludeProcesses: [])
      d.name = "Notulis"; d.isPrivate = true; d.muteBehavior = .unmuted
      try cek(AudioHardwareCreateProcessTap(d, &tap), "membuka audio sistem")
      let uidUtama = try Perangkat.teks(utama, kAudioDevicePropertyDeviceUID)
      let isi: [String: Any] = [
        kAudioAggregateDeviceNameKey: "Notulis", kAudioAggregateDeviceUIDKey: UUID().uuidString,
        kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false,
        kAudioAggregateDeviceTapAutoStartKey: false,   // kalau menyala, rekaman baru mulai saat ada yang bersuara
        kAudioAggregateDeviceMainSubDeviceKey: uidUtama,
        kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uidUtama]],
        kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: try Perangkat.teks(tap, kAudioTapPropertyUID), kAudioSubTapDriftCompensationKey: true]],
      ]
      try cek(AudioHardwareCreateAggregateDevice(isi as CFDictionary, &gabungan), "menggabungkan mic dan audio sistem")
      lajuNyata = try Perangkat.laju(gabungan)
      let susunan = try Perangkat.kanalInput(gabungan)
      guard susunan.reduce(0, +) == kanalMic + 1 else { throw Galat("susunan kanal tidak terduga: \(susunan), mic \(kanalMic) kanal") }
    } catch {
      if gabungan != 0 { AudioHardwareDestroyAggregateDevice(gabungan) }
      if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
      ring.deallocate()
      throw error
    }
    laju = lajuNyata
    do {
      try cek(AudioDeviceCreateIOProcIDWithBlock(&proc, gabungan, nil) { [unowned self] _, data, t, _, _ in self.terima(data, t.pointee) }, "menyiapkan rekaman")
      try cek(AudioDeviceStart(gabungan, proc), "memulai rekaman")
    } catch { berhenti(); throw error }
  }
  deinit { berhenti(); ring.deallocate() }

  /// Berjalan di thread audio: tanpa alokasi, tanpa kunci.
  private func terima(_ data: UnsafePointer<AudioBufferList>, _ t: AudioTimeStamp) {
    let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: data))
    guard let b0 = abl.first, b0.mNumberChannels > 0 else { return }
    let n = Int(b0.mDataByteSize) / 4 / Int(b0.mNumberChannels)
    if sampelBerikut >= 0, t.mSampleTime - sampelBerikut > 0.5 {
      let l = Int(t.mSampleTime - sampelBerikut); hutang += l; hilang.add(l, ordering: .relaxed)
    }
    sampelBerikut = t.mSampleTime + Double(n)
    var w = tulis.load(ordering: .relaxed)
    let ruang = kapasitas - (w - bacaan.load(ordering: .acquiring))
    if n + min(hutang, kapasitas / 2) > ruang { hutang += n; hilang.add(n, ordering: .relaxed); return }
    // Frame yang hilang diisi hening supaya garis waktu tidak bergeser.
    if hutang > 0 {
      let isi = min(hutang, kapasitas / 2)
      for i in 0..<isi { let s = ((w + i) % kapasitas) * 2; ring[s] = 0; ring[s + 1] = 0 }
      w += isi; hutang -= isi
    }
    for i in 0..<n { ring[((w + i) % kapasitas) * 2 + 1] = 0 }
    var k = 0
    for b in abl {
      let c = Int(b.mNumberChannels)
      guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { k += c; continue }
      for j in 0..<c {
        // Urutan kanal: semua kanal mic, lalu tap. Dari mic dipakai kanal pertama.
        let tujuan = k == kanalMic ? 0 : (k == 0 ? 1 : -1)
        if tujuan >= 0 { for i in 0..<n { ring[((w + i) % kapasitas) * 2 + tujuan] = p[i * c + j] } }
        k += 1
      }
    }
    tulis.store(w + n, ordering: .releasing)
  }

  func ambil() -> [Float] {
    let w = tulis.load(ordering: .acquiring), r = bacaan.load(ordering: .relaxed), n = w - r
    let h = [Float](unsafeUninitializedCapacity: n * 2) { b, jumlah in
      for i in 0..<n { let s = ((r + i) % kapasitas) * 2; b[i * 2] = ring[s]; b[i * 2 + 1] = ring[s + 1] }
      jumlah = n * 2
    }
    bacaan.store(w, ordering: .releasing)
    return h
  }
  func ambilHilang() -> Int { hilang.exchange(0, ordering: .relaxed) }

  func perluSambungUlang() -> String? {
    if kanalMic > 0 {
      let m = Perangkat.mic
      if m != mic { return m == 0 ? "mic \(namaMic) terlepas" : "mic berganti dari \(namaMic) ke \(Perangkat.nama(m))" }
    }
    if let l = try? Perangkat.laju(gabungan), l != laju { return "laju audio \(namaMic) berubah" }
    return nil
  }

  func berhenti() {
    if let proc { AudioDeviceStop(gabungan, proc); AudioDeviceDestroyIOProcID(gabungan, proc) }
    proc = nil
    if gabungan != 0 { AudioHardwareDestroyAggregateDevice(gabungan); gabungan = 0 }
    if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
  }
}

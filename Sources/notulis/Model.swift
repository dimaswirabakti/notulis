import Foundation
import NotulisInti
import SpeakerKit
import WhisperKit

enum Model {
  static let varian = "openai_whisper-large-v3"
  static let akar = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Notulis")
  static let hub = akar.appending(path: "model")
  static let whisper = hub.appending(path: "models/argmaxinc/whisperkit-coreml/\(varian)")
  static let speaker = hub.appending(path: "models/argmaxinc/speakerkit-coreml")
  static let localvqe = akar.appending(path: "localvqe")
  static var pustakaGema: URL { localvqe.appending(path: "liblocalvqe.dylib") }
  /// Ditulis setelah unduhan selesai, supaya unduhan yang terputus tidak dianggap lengkap.
  static let penanda = akar.appending(path: "model/lengkap-\(varian)")

  /// Bagian yang belum siap, kosong kalau semua lengkap.
  static func yangKurang(gema: URL) -> [String] {
    let ada = { (u: URL) in FileManager.default.fileExists(atPath: u.path) }
    var kurang: [String] = []
    if !ada(penanda) || !ada(whisper) { kurang.append("model Whisper large-v3 dan SpeakerKit") }
    if !ada(pustakaGema) || !ada(gema) { kurang.append("LocalVQE (penghapus gema)") }
    return kurang
  }

  static func unduh() async throws {
    print("Mengunduh model ke \(hub.path)\n  Whisper large-v3: sekitar 3,1 GB\n  SpeakerKit: sekitar 33 MB")
    try FileManager.default.createDirectory(at: hub, withIntermediateDirectories: true)
    _ = try await WhisperKit.download(variant: varian, downloadBase: hub) { p in
      print(String(format: "\r  Whisper %3.0f%%", p.fractionCompleted * 100), terminator: ""); fflush(stdout)
    }
    print("\nMenyiapkan model untuk chip ini. Pertama kali bisa beberapa menit.")
    let w = try await muatWhisper(bolehUnduh: true)
    await w.unloadModels()
    let s = try await SpeakerKit(PyannoteConfig(downloadBase: hub.path, download: true, load: true, verbose: false))
    await s.unloadModels()
    try Data().write(to: penanda)
  }

  /// Tanpa `bolehUnduh`, semua dibaca dari disk sehingga pemrosesan tidak menyentuh jaringan.
  static func muatWhisper(bolehUnduh: Bool = false) async throws -> WhisperKit {
    try await WhisperKit(WhisperKitConfig(
      downloadBase: hub, modelFolder: whisper.path, tokenizerFolder: hub,
      verbose: false, logLevel: .error, prewarm: false, load: true, download: bolehUnduh))
  }
}

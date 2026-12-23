import ArgumentParser
import Foundation
import NotulisInti
import WhisperKit

@main
struct Notulis: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "notulis",
    abstract: "Merekam meeting online dan mengubahnya menjadi transkrip, sepenuhnya di Mac ini.",
    version: "0.1.0",
    subcommands: [Start.self, Process.self, Setup.self, Wer.self])

  static func main() async {
    setvbuf(stdout, nil, _IOLBF, 0)   // peringatan harus langsung terlihat walau keluaran dialihkan ke file
    await main(nil)
  }
}

struct Setup: AsyncParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Mengunduh dan menyiapkan model (satu kali).")
  func run() async throws {
    if Model.yangKurang(gema: Model.localvqe.appending(path: Gema.modelBawaan)).contains(where: { $0.contains("Whisper") }) { try await Model.unduh() }
    let sisa = Model.yangKurang(gema: Model.localvqe.appending(path: Gema.modelBawaan))
    print(sisa.isEmpty ? "Semua siap." : "Masih kurang: \(sisa.joined(separator: ", ")). Jalankan scripts/pasang-localvqe.sh")
  }
}

struct Process: AsyncParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Memproses rekaman yang pemrosesannya gagal atau terputus.")
  @Argument(help: "Folder meeting, misalnya ~/Meetings/2026-12-23_14-00") var folder: String
  @Flag(help: "Ganti mode rekaman ini.") var mode: PilihanMode?
  @Option(help: "Jumlah orang lain di meeting, tidak termasuk kamu. Mengganti jumlah yang tercatat saat merekam.") var peserta: Int?
  @Option(help: .hidden) var modelGema = Gema.modelBawaan
  @Flag(help: .hidden) var simpanRincian = false
  @Flag(help: .hidden) var pakaiRincian = false

  func validate() throws { try cekPeserta(peserta) }

  func run() async throws {
    let u = URL(filePath: (folder as NSString).expandingTildeInPath, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: u.appending(path: "rekaman.caf").path) else { throw Galat("Tidak ada rekaman.caf di \(u.path)") }
    let tersimpan = try? CatatanRekaman.baca(u.appending(path: "rekaman.json"))
    let m = mode?.mode ?? tersimpan?.mode ?? .speaker
    let jumlah = peserta ?? tersimpan?.peserta
    print("Mode: \(m.keterangan)" + (jumlah.map { " | Peserta: \($0)" } ?? ""))
    let kurang = Model.yangKurang(gema: Model.localvqe.appending(path: modelGema)).filter { m == .speaker || !$0.contains("LocalVQE") }
    guard pakaiRincian || kurang.isEmpty else { throw Galat("Belum terpasang: \(kurang.joined(separator: ", ")). Lihat README bagian pemasangan.") }
    let jaga = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Memproses rekaman")
    defer { ProcessInfo.processInfo.endActivity(jaga) }
    try await Pemroses(folder: u, mode: m, peserta: jumlah, modelGema: modelGema, simpanRincian: simpanRincian, pakaiRincian: pakaiRincian).jalankan()
  }
}

func cekPeserta(_ n: Int?) throws {
  if let n, !(1...20).contains(n) { throw ValidationError("--peserta harus 1 sampai 20.") }
}

enum PilihanMode: String, EnumerableFlag {
  case earphone, speaker
  var mode: Mode { self == .earphone ? .earphone : .speaker }
  static func help(for v: Self) -> ArgumentHelp? { v == .earphone ? "Suara meeting hanya terdengar di earphone." : "Suara meeting keluar dari speaker (default)." }
}

/// Alat ukur untuk pengembang: mentranskrip daftar file 16 kHz dengan pemotong dan opsi yang sama dengan produk.
struct Wer: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "uji-transkripsi", shouldDisplay: false)
  @Argument var daftar: String
  func run() async throws {
    let w = try await Model.muatWhisper()
    let p = Pemroses(folder: URL(filePath: "/"), mode: .earphone, modelGema: "")
    for b in try String(contentsOfFile: daftar, encoding: .utf8).split(separator: "\n") {
      let x = try AudioProcessor.loadAudioAsFloatArray(fromPath: String(b)), t = Date()
      let (k, _) = try await p.transkripsi(w, x, "")
      let j = try JSONEncoder().encode(k)
      print("HASIL\t\(b)\t\(Double(x.count) / 16_000)\t\(Date().timeIntervalSince(t))\t\(String(decoding: j, as: UTF8.self))")
    }
  }
}

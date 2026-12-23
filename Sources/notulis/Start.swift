import AVFoundation
import ArgumentParser
import Foundation
import NotulisInti
import Synchronization

private let mintaBerhenti = Atomic<Bool>(false)

struct Start: AsyncParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Merekam meeting, lalu membuat transkrip setelah Ctrl+C.")
  @Flag(help: "Suara meeting hanya terdengar di earphone/headset.") var earphone = false
  @Option(help: "Jumlah orang lain di meeting, tidak termasuk kamu. Tekan + saat ada yang bergabung. Tanpa ini, jumlahnya ditebak.") var peserta: Int?

  func validate() throws { try cekPeserta(peserta) }

  func run() async throws {
    let folder = try await rekam(mode: earphone ? .earphone : .speaker)
    print("\nMemproses rekaman. Kalau terputus, lanjutkan dengan:\n  notulis process \"\(folder.path)\"\n")
    var p = Process(); p.folder = folder.path; p.mode = nil; p.peserta = nil; p.modelGema = Gema.modelBawaan; p.simpanRincian = false; p.pakaiRincian = false
    try await p.run()
  }

  private func rekam(mode: Mode) async throws -> URL {
    // Menguji sambungan Core Audio tanpa merekam mic. Tidak dipakai saat pemakaian biasa.
    let tanpaMic = ProcessInfo.processInfo.environment["NOTULIS_UJI_TANPA_MIC"] == "1"
    if !tanpaMic { try await pastikanIzinMic() }
    let akar = ProcessInfo.processInfo.environment["NOTULIS_FOLDER"].map { URL(filePath: $0, directoryHint: .isDirectory) }
      ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Meetings")
    try FileManager.default.createDirectory(at: akar, withIntermediateDirectories: true)
    let bebas = try akar.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
    // Satu jam sekitar 0,7 GB; 3 GB cukup untuk meeting 3 jam beserta hasilnya.
    guard bebas > 3_000_000_000 else { throw Galat("Disk kosong tinggal \(bebas / 1_000_000) MB. Sediakan minimal 3 GB sebelum merekam.") }
    let kurang = Model.yangKurang(gema: Model.localvqe.appending(path: Gema.modelBawaan))
    if !kurang.isEmpty { print("PERINGATAN: belum terpasang: \(kurang.joined(separator: ", ")). Rekaman tetap berjalan, tetapi transkrip baru bisa dibuat setelah itu dipasang.") }

    let jaga = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Merekam meeting")
    defer { ProcessInfo.processInfo.endActivity(jaga) }

    let p = try Penangkap(tanpaMic: tanpaMic)
    guard try tanpaMic || Nada.tapHidup(laju: p.laju, ambil: { p.ambil() }) else {
      p.berhenti()
      throw Galat("""
        Audio sistem tidak tertangkap, jadi suara peserta tidak akan terekam.
        Buka System Settings > Privacy & Security > Screen & System Audio Recording,
        nyalakan Terminal di bagian System Audio Recording Only, lalu tutup dan buka lagi Terminal.
        """)
    }
    let mulai = Date(), f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm"
    var folder = akar.appending(path: f.string(from: mulai)), n = 2
    while FileManager.default.fileExists(atPath: folder.path) { folder = akar.appending(path: "\(f.string(from: mulai))-\(n)"); n += 1 }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    let interaktif = isatty(1) == 1
    _ = p.ambil()   // buang audio dari masa pengecekan
    var sesi: SesiRekam!
    sesi = try SesiRekam(folder: folder, mode: mode, peserta: peserta, mulai: mulai, sumber: p, jam: { Date().timeIntervalSince1970 },
      sambung: { try Penangkap(tanpaMic: tanpaMic) },
      cekTap: { laju, tarik in try tanpaMic || Nada.tapHidup(laju: laju, ambil: tarik) },
      kabar: { isi in print("\(interaktif ? "\r\u{1B}[K" : "")[\(waktu(sesi?.detik ?? 0))] \(isi)" + (isi.contains("PERINGATAN") && interaktif ? "\u{07}" : "")) })
    for s in [SIGINT, SIGTERM, SIGHUP] { signal(s) { _ in mintaBerhenti.store(true, ordering: .relaxed) } }

    print("Mode: \(mode.keterangan)")
    print("Mic: \(p.namaMic) | Output: \(Perangkat.nama(Perangkat.output))")
    print("Merekam ke \(folder.path)")
    print("Tekan Ctrl+C untuk berhenti dan membuat transkrip.")
    // Tombol hanya dibaca kalau jumlah peserta diisi; tanpa itu tidak ada yang diubah di Terminal.
    let tombol = peserta == nil ? nil : Tombol()
    defer { tombol?.kembalikan() }
    if let n = peserta { print("Peserta: \(n)." + (tombol == nil ? "" : " Tekan + kalau ada orang baru bergabung, - kalau salah tekan. Yang keluar tidak perlu dikurangi.")) }
    print("")

    var output = Perangkat.output, putaran = 0
    do {
      while !mintaBerhenti.load(ordering: .relaxed) {
        try await Task.sleep(for: .milliseconds(200)); putaran += 1
        try sesi.langkah()
        for c in tombol?.baca() ?? [] {
          if c == "+" || c == "=" { try sesi.ubahPeserta(1) } else if c == "-" { try sesi.ubahPeserta(-1) }
        }
        if interaktif { tampilkan(sesi) }
        if putaran % 5 == 0 {
          let o = Perangkat.output
          if o != output { print("\r\u{1B}[K[\(waktu(sesi.detik))] PERINGATAN: output berganti ke \(Perangkat.nama(o))." + (mode == .earphone ? " Mode earphone mengira suara peserta tidak terdengar di mic." : "")); output = o }
        }
        if putaran % 25 == 0 { try sesi.amankan() }
        if putaran % 300 == 0, let b = try? akar.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, b < 1_000_000_000 {
          print("\r\u{1B}[KPERINGATAN: disk kosong tinggal \(b / 1_000_000) MB.")
        }
      }
      try sesi.selesai()
    } catch {
      print("\nREKAMAN BERHENTI karena galat: \(error)\nBagian yang sudah terekam aman di \(folder.path)")
      throw error
    }
    for s in [SIGINT, SIGTERM, SIGHUP] { signal(s, SIG_DFL) }
    print("\nRekaman selesai: \(waktu(sesi.detik)).")
    return folder
  }

  private func tampilkan(_ s: SesiRekam) {
    func batang(_ d: Double) -> String { let n = Int(max(0, min(10, (d + 60) / 6))); return String(repeating: "█", count: n) + String(repeating: "░", count: 10 - n) }
    let l = s.level
    guard l.tersambung else { print("\r\u{1B}[K\(waktu(s.detik))  TERPUTUS, menyambung ulang...", terminator: ""); fflush(stdout); return }
    let ss = l.sistemSunyi >= 5 ? "hening \(Int(l.sistemSunyi)) dtk" : String(format: "%4.0f dB", l.sistem)
    let sm = l.micSunyi >= 1 ? "SUNYI \(Int(l.micSunyi)) dtk" : String(format: "%4.0f dB", l.mic)
    print("\r\u{1B}[K\(waktu(s.detik))  peserta \(batang(l.sistem)) \(ss)   mic \(batang(l.mic)) \(sm)", terminator: ""); fflush(stdout)
  }

  private func pastikanIzinMic() async throws {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: return
    case .notDetermined:
      print("macOS akan meminta izin mikrofon untuk Terminal. Klik Izinkan.")
      if await AVCaptureDevice.requestAccess(for: .audio) { return }
    default: break
    }
    throw Galat("Izin mikrofon belum diberikan. Buka System Settings > Privacy & Security > Microphone, nyalakan Terminal, lalu coba lagi.")
  }
}

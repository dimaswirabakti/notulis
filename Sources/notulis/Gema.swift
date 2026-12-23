import Foundation
import NotulisInti

/// Penghapus gema LocalVQE lewat C API-nya, dimuat saat dibutuhkan.
struct Gema {
  static let modelBawaan = "localvqe-v1.4-aec-200K-f32.gguf"
  private typealias Baru = @convention(c) (UnsafePointer<CChar>) -> UInt
  private typealias Bebas = @convention(c) (UInt) -> Void
  private typealias Proses = @convention(c) (UInt, UnsafePointer<Float>, UnsafePointer<Float>, Int32, UnsafeMutablePointer<Float>) -> Int32
  private let baru: Baru, bebas: Bebas, frame: Proses, model: URL

  init(model: String) throws {
    self.model = Model.localvqe.appending(path: model)
    guard FileManager.default.fileExists(atPath: self.model.path), let h = dlopen(Model.pustakaGema.path, RTLD_NOW | RTLD_LOCAL) else {
      throw Galat("LocalVQE belum terpasang. Jalankan scripts/pasang-localvqe.sh")
    }
    func ambil<T>(_ n: String, _: T.Type) throws -> T {
      guard let p = dlsym(h, n) else { throw Galat("LocalVQE tidak punya fungsi \(n)") }
      return unsafeBitCast(p, to: T.self)
    }
    baru = try ambil("localvqe_new", Baru.self); bebas = try ambil("localvqe_free", Bebas.self)
    frame = try ambil("localvqe_process_frame_f32", Proses.self)
  }

  /// Mic tanpa suara speaker, 16 kHz, panjang sama dengan masukan. Jendela sintesis model menunda keluaran satu hop (16 ms).
  func hapus(mic: [Float], sistem: [Float], kemajuan: (Double) -> Void) throws -> [Float] {
    // Pustakanya menulis log pemuatan ke stdout dan stderr; alihkan sebentar.
    fflush(stdout)
    let layar = dup(1), galat = dup(2), nol = open("/dev/null", O_WRONLY)
    dup2(nol, 1); dup2(nol, 2)
    let ctx = baru(model.path)
    fflush(stdout)
    dup2(layar, 1); dup2(galat, 2)
    for f in [layar, galat, nol] { close(f) }
    guard ctx != 0 else { throw Galat("model gema \(model.lastPathComponent) gagal dimuat") }
    defer { bebas(ctx) }
    let hop = 256, n = mic.count
    var keluar = [Float](); keluar.reserveCapacity(n + hop * 2)
    var a = [Float](repeating: 0, count: hop), b = a, o = a
    for m in stride(from: 0, to: n + hop, by: hop) {
      for i in 0..<hop { a[i] = m + i < n ? mic[m + i] : 0; b[i] = m + i < sistem.count ? sistem[m + i] : 0 }
      let r = frame(ctx, a, b, Int32(hop), &o)
      guard r == 0 else { throw Galat("penghapusan gema gagal di detik \(m / 16_000) (kode \(r))") }
      keluar.append(contentsOf: o)
      if (m / hop) % 3750 == 0 { kemajuan(Double(m) / Double(max(1, n))) }
    }
    return Array(keluar[hop..<(hop + n)])
  }
}

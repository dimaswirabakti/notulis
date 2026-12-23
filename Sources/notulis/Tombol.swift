import Darwin

/// Membaca tombol tanpa menunggu Enter. Ctrl+C tetap berfungsi karena ISIG tidak dimatikan.
final class Tombol {
  private var asli = termios()

  /// nil kalau masukan bukan Terminal atau program berjalan di latar belakang.
  init?() {
    guard isatty(0) == 1, tcgetpgrp(0) == getpgrp(), tcgetattr(0, &asli) == 0 else { return nil }
    var t = asli
    t.c_lflag &= ~tcflag_t(ICANON | ECHO)
    guard tcsetattr(0, TCSANOW, &t) == 0 else { return nil }
  }
  func baca() -> [Character] {
    var p = pollfd(fd: 0, events: Int16(POLLIN), revents: 0), b = [UInt8](repeating: 0, count: 32)
    guard tcgetpgrp(0) == getpgrp(), poll(&p, 1, 0) > 0, p.revents & Int16(POLLIN) != 0 else { return [] }
    let n = read(0, &b, b.count)
    return n > 0 ? b[..<n].map { Character(UnicodeScalar($0)) } : []
  }
  func kembalikan() { tcsetattr(0, TCSANOW, &asli) }
}

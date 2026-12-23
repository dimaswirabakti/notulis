#!/bin/zsh
# Membangun Notulis, memasangnya ke ~/.local/bin, lalu menyiapkan LocalVQE dan model (sekitar 3,1 GB, satu kali).
set -e
cd "${0:A:h}/.."
swift build -c release
mkdir -p ~/.local/bin
cp .build/release/notulis ~/.local/bin/notulis
[ -f ~/Library/Application\ Support/Notulis/localvqe/liblocalvqe.dylib ] || ./scripts/pasang-localvqe.sh
~/.local/bin/notulis setup
command -v notulis >/dev/null || echo "Tambahkan ini ke ~/.zshrc, lalu buka Terminal baru:  export PATH=\"\$HOME/.local/bin:\$PATH\""

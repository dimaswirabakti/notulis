#!/bin/zsh
# Menjalankan tes. Tanpa Xcode penuh, plugin Swift Testing dari Command Line Tools harus ditunjuk sendiri.
cd "${0:A:h}/.."
P=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if [[ $(xcode-select -p) == */CommandLineTools && -d $P ]]; then
  exec swift test -Xswiftc -plugin-path -Xswiftc $P "$@"
fi
exec swift test "$@"

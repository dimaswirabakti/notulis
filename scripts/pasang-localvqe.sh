#!/bin/zsh
# Membangun LocalVQE (Apache-2.0) dan mengunduh modelnya ke ~/Library/Application Support/Notulis/localvqe.
# CMake yang belum ada dipasang di lingkungan Python sementara, bukan di sistem.
set -e
REVISI=cf5bac96b3b1b49d6b0ca2ca2d75534785fc038c
HF=https://huggingface.co/LocalAI-io/LocalVQE/resolve/main
TUJUAN=~/Library/Application\ Support/Notulis/localvqe
KERJA=$(mktemp -d); trap 'rm -rf "$KERJA"' EXIT
mkdir -p "$TUJUAN"
if command -v cmake >/dev/null; then CMAKE=cmake
else python3 -m venv "$KERJA/venv" && "$KERJA/venv/bin/pip" -q install 'cmake>=3.20'; CMAKE="$KERJA/venv/bin/cmake"; fi
git init -q "$KERJA/src" && cd "$KERJA/src"
git fetch -q --depth 1 https://github.com/localai-org/LocalVQE.git $REVISI && git checkout -q FETCH_HEAD
git submodule update -q --init --recursive --depth 1
echo "Membangun LocalVQE..."
"$CMAKE" -S ggml -B build -DCMAKE_BUILD_TYPE=Release -DLOCALVQE_BUILD_SHARED=ON -DGGML_METAL=OFF > "$KERJA/log" 2>&1 || { tail -20 "$KERJA/log"; exit 1; }
"$CMAKE" --build build -j --target localvqe_shared >> "$KERJA/log" 2>&1 || { tail -20 "$KERJA/log"; exit 1; }
cp -L build/liblocalvqe.dylib "$TUJUAN/liblocalvqe.dylib"
cp LICENSE "$TUJUAN/LICENSE"
for m in ${@:-localvqe-v1.4-aec-200K-f32.gguf}; do
  [ -f "$TUJUAN/$m" ] || { echo "Mengunduh $m"; curl -fL --progress-bar -o "$TUJUAN/$m.sebagian" "$HF/$m" && mv "$TUJUAN/$m.sebagian" "$TUJUAN/$m"; }
done
echo "Selesai: $TUJUAN"

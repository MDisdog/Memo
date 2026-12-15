#!/usr/bin/env bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
arch="${1:-$(uname -m)}"
out_lib="${2:-${TMPDIR:-/tmp}/memo-box2d-v3.1.1-$arch.a}"

if [[ -f "$out_lib" ]]; then
  newest_src="$(find "$source_dir/Vendor/box2d" -type f \( -name '*.c' -o -name '*.h' \) -newer "$out_lib" | head -n 1 || true)"
  if [[ -z "$newest_src" ]]; then
    printf '%s\n' "$out_lib"
    exit 0
  fi
fi

obj_dir="$(mktemp -d "${TMPDIR:-/tmp}/memo-box2d-obj.XXXXXXXX")"
trap 'rm -rf "$obj_dir"' EXIT

for src in "$source_dir"/Vendor/box2d/src/*.c; do
  name="$(basename "$src" .c)"
  xcrun clang -O2 -std=gnu17 -arch "$arch" -mmacosx-version-min=14.0 \
    -DNDEBUG -DBOX2D_ENABLE_SIMD \
    -I"$source_dir/Vendor/box2d/include" \
    -I"$source_dir/Vendor/box2d/src" \
    -c "$src" -o "$obj_dir/$name.o" &
done
wait

tmp_lib="$obj_dir/libbox2d.a"
xcrun ar rcs "$tmp_lib" "$obj_dir"/*.o
xcrun ranlib "$tmp_lib"
mv -f "$tmp_lib" "$out_lib"
printf '%s\n' "$out_lib"

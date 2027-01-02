#!/usr/bin/env bash
set -euo pipefail

lib=$1
stdx=$2
compiler=$3
shim=$4
tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# The fragment entry point is internal to stdx.syntax.
sources=()
for src in "$stdx"/*.cj; do
    case "$src" in *_test.cj|*_wasmjs.cj) continue ;; esac
    sources+=("$src")
done
cjc -j 4 "${sources[@]}" "$tests/fragment.cj" --output-type=staticlib -o "$out/libstdx.syntax.a"

flags=()
for pkg in parse option ast lex utils basic; do
    path="$compiler/$pkg@cjcj"
    flags+=(--import-path "$path" -L "$path" "-l$pkg@cjcj")
done
cjc -j 4 --import-path "$lib" -L "$lib" -lcjsyntax "${flags[@]}" \
    --import-path "$out" -L "$out" -lstdx.syntax -L "$shim" -lcjselfhost_support \
    "$tests/main.cj" -o "$out/compare"
"$out/compare"

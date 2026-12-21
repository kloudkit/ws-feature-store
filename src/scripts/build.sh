#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
STORE="$(realpath "${STORE:-src/store.yaml}")"
export STORE

case "${SUBDIR:-$(uname -m)}" in
  x86_64 | linux-64) subdir=linux-64 ;;
  aarch64 | linux-aarch64) subdir=linux-aarch64 ;;
esac

rattler-build build --experimental --recipe-dir src/recipes --target-platform "${subdir}" \
  --test native --output-dir output --channel conda-forge \
  --variant "name=$(yq '.kloudkit | with_entries(select(.value.recipe == null)) | keys | join(",")' "${STORE}")" \
  --variant "php=$(yq '."conda-forge".php | join(",")' "${STORE}")"

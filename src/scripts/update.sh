#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
store="${STORE:-src/store.yaml}"

sha256() {
  curl -fsSL --retry 5 --retry-all-errors "$1" | sha256sum | cut -d' ' -f1
}

for name in $(yq '.kloudkit | keys | .[]' "${store}"); do
  entry=".kloudkit.\"${name}\""
  url="$(yq "${entry}.url" "${store}")"
  current="$(yq "${entry}.version" "${store}")"
  tag="$(grep -oE '[^/]*\{version\}[^/]*' <<< "${url}" | head -1)"
  line="$([[ "${name}" == php-gd ]] && echo "${current%.*}." || true)"
  version="$(git ls-remote --tags --refs "https://github.com/$(cut -d/ -f4,5 <<< "${url}")" \
    | sed -n "s|.*refs/tags/${tag%%\{version\}*}\([0-9][0-9.]*\)$|\1|p" \
    | grep "^${line}" | sort -V | tail -1)" || true

  [[ -n "${version}" ]] || { echo "${name}: no release tag" >&2; exit 1; }
  [[ "${version}" == "${current}" ]] && continue
  url="${url//\{version\}/${version}}"

  if [[ "${url}" == *"{arch}"* ]]; then
    amd64="$(sha256 "${url//\{arch\}/amd64}")"
    arm64="$(sha256 "${url//\{arch\}/arm64}")"
    AMD64="${amd64}" ARM64="${arm64}" yq -i "${entry}.sha256 = {\"linux-64\": strenv(AMD64), \"linux-aarch64\": strenv(ARM64)}" "${store}"
  else
    sha="$(sha256 "${url}")"
    SHA="${sha}" yq -i "${entry}.sha256 = strenv(SHA)" "${store}"
  fi
  VERSION="${version}" yq -i "${entry}.version = strenv(VERSION)" "${store}"
  echo "${name}: ${current} -> ${version}"
done

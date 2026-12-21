#!/usr/bin/env bash
set -euo pipefail

store="${STORE:-src/store.yaml}"

sha256() {
  curl -fsSL --retry 5 --retry-all-errors "$1" | sha256sum | cut -d' ' -f1
}

yq '.kloudkit | to_entries[] | [.key, .value.url, .value.version] | @tsv' "${store}" | while IFS=$'\t' read -r name url current; do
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
    sha="{linux-64: \"${amd64}\", linux-aarch64: \"${arm64}\"}"
  else
    sha="\"$(sha256 "${url}")\""
  fi
  version="${version}" sha="${sha}" yq -i ".kloudkit.\"${name}\" |= (.version = strenv(version) | .sha256 = env(sha) | (.sha256 | select(tag == \"!!map\")) style=\"\")" "${store}"
  echo "${name}: ${current} -> ${version}"
done

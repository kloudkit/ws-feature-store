#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
store="${STORE:-src/store.yaml}"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

fetch() {
  curl -fsSL --retry 5 --retry-all-errors "$@"
}

latest() {
  local url="$1" version="$2" repo pkg

  case "${url}" in
    https://github.com/*/releases/download/*)
      repo="$(cut -d/ -f4,5 <<< "${url}")"
      fetch ${GH_TOKEN:+-H "Authorization: Bearer ${GH_TOKEN}"} \
        "https://api.github.com/repos/${repo}/releases/latest" | jq -r '.tag_name | ltrimstr("v")'
      ;;
    https://getcomposer.org/download/*)
      fetch https://getcomposer.org/versions | jq -r '.stable[0].version'
      ;;
    https://www.php.net/distributions/*)
      fetch "https://www.php.net/releases/?json&version=${version%.*}" | jq -r .version
      ;;
    https://pecl.php.net/get/*)
      pkg="${url##*/}"
      fetch "https://pecl.php.net/rest/r/${pkg%%-*}/latest.txt"
      ;;
    *)
      echo "${version}"
      ;;
  esac
}

arch() {
  case "$1" in
    linux-64) echo amd64 ;;
    linux-aarch64) echo arm64 ;;
    *) echo "" ;;
  esac
}

checksum() {
  local url="$1"

  fetch -o "${work}/file" "${url}"
  sha256sum "${work}/file" | cut -d' ' -f1
}

for name in $(yq '.kloudkit | keys | .[]' "${store}"); do
  entry=".kloudkit.\"${name}\""
  template="$(yq "${entry}.url" "${store}")"
  current="$(yq "${entry}.version" "${store}")"
  version="$(latest "${template}" "${current}")"
  url="${template//\{version\}/${version}}"

  if [[ -z "${version}" || "${version}" == null ]]; then
    echo "${name}: no upstream release found" >&2
    exit 1
  fi

  if [[ "$(yq "${entry}.sha256 | tag" "${store}")" == "!!map" ]]; then
    for subdir in $(yq "${entry}.sha256 | keys | .[]" "${store}"); do
      old="$(yq "${entry}.sha256.\"${subdir}\"" "${store}")"
      [[ "${version}" == "${current}" && -n "${old}" ]] && continue
      SHA="$(checksum "${url//\{arch\}/$(arch "${subdir}")}")" \
        yq -i "${entry}.sha256.\"${subdir}\" = strenv(SHA)" "${store}"
    done
  elif [[ "${version}" != "${current}" || -z "$(yq "${entry}.sha256" "${store}")" ]]; then
    SHA="$(checksum "${url}")" yq -i "${entry}.sha256 = strenv(SHA)" "${store}"
  fi

  if [[ "${version}" != "${current}" ]]; then
    VERSION="${version}" yq -i "${entry}.version = strenv(VERSION)" "${store}"
    echo "${name}: ${current} -> ${version}"
  else
    echo "${name}: ${version}"
  fi
done

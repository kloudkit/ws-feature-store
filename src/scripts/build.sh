#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
store="${STORE:-src/store.yaml}"

case "${SUBDIR:-$(uname -m)}" in
  x86_64 | linux-64) subdir=linux-64 arch=amd64 ;;
  aarch64 | linux-aarch64) subdir=linux-aarch64 arch=arm64 ;;
  *) echo "unsupported platform: ${SUBDIR:-$(uname -m)}" >&2; exit 1 ;;
esac

php_lines="$(yq '."conda-forge".php // [] | join(",")' "${store}")"

for name in $(yq '.kloudkit | keys | .[]' "${store}"); do
  entry=".kloudkit.\"${name}\""
  field() { yq "${entry}.$1 // \"\"" "${store}"; }

  recipe="$(field recipe)"
  version="$(field version)"
  test="$(field test)"
  key="${subdir}"
  variant=()

  if [[ "$(field noarch)" == true ]]; then
    [[ "${subdir}" == linux-64 ]] || continue
    key=noarch
  fi

  case "${recipe}" in
    php-gd) variant=(--variant "php=${version%.*}") ;;
    php-*) variant=(--variant "php=${php_lines}") ;;
  esac

  if [[ "$(yq "${entry}.sha256 | tag" "${store}")" == "!!map" ]]; then
    sha256="$(yq "${entry}.sha256.\"${key}\" // \"\"" "${store}")"
  else
    sha256="$(field sha256)"
  fi

  url="$(field url)"
  url="${url//\{version\}/${version}}"
  url="${url//\{arch\}/${arch}}"

  echo "==> ${name} ${version} (${key})"
  STORE_NAME="${name}" \
  STORE_VERSION="${version}" \
  STORE_URL="${url}" \
  STORE_SHA256="${sha256}" \
  STORE_BIN="$(field bin)" \
  STORE_PLUGIN="$(field plugin)" \
  STORE_NOARCH="$(field noarch)" \
  STORE_DEPENDS="$(field depends)" \
  STORE_TEST="${test:---version}" \
    rattler-build build \
      --recipe "src/recipes/${recipe:-repack}/recipe.yaml" \
      --target-platform "${subdir}" \
      --test native \
      --output-dir output \
      --channel conda-forge \
      "${variant[@]}"
done

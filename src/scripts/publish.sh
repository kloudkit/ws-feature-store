#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
channels="${CHANNELS:-channels}"
scripts="${PWD}/src/scripts"

usage() {
  echo "usage: $0 <registry>[/<prefix>] | --oci-layout <dir>" >&2
  exit 2
}

case "${1:-}" in
  --oci-layout)
    [[ -n "${2:-}" ]] || usage
    mkdir -p "$2"
    LAYOUT=--oci-layout
    TARGET="$(realpath "$2")"
    ;;
  "" | -*) usage ;;
  *)
    LAYOUT=""
    TARGET="${1%/}"
    ;;
esac
export LAYOUT TARGET

push_repo() {
  local repo="$1" entry
  shift
  for entry in "$@"; do
    oras push ${LAYOUT} --disable-path-validation "${TARGET}/${repo}:${entry%%=*}" "${entry#*=}" > /dev/null \
      || return 1
  done
  echo "${repo}: $#"
}
export -f push_repo

for channel in "${channels}"/*/; do
  channel="$(basename "${channel}")"
  if [[ ! -f "${channels}/${channel}/noarch/repodata.json" ]]; then
    echo "${channel} has no noarch/repodata.json" >&2
    exit 1
  fi

  for subdir in linux-64 linux-aarch64 noarch; do
    dir="${channels}/${channel}/${subdir}"
    [[ -f "${dir}/repodata.json" ]] || continue

    (
      cd "${dir}"
      jq -r -L "${scripts}" --arg prefix "${channel}/${subdir}" '
        include "oci";
        oci_records | group_by(.name)[]
        | ["\($prefix)/\(.[0] | oci_name)"] + map("\(oci_tag)=\(.file):\(.media)")
        | join(" ")
      ' repodata.json | xargs -r -P "${PUBLISH_JOBS:-8}" -L 1 bash -c 'push_repo "$@"' _

      oras push ${LAYOUT} --disable-path-validation \
        "${TARGET}/${channel}/${subdir}/repodata.json:latest" \
        "repodata.json:application/vnd.conda.repodata.v1+json" > /dev/null
    )
    echo "${channel}/${subdir}/repodata.json: latest"
  done
done

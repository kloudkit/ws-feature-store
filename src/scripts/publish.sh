#!/usr/bin/env bash
set -euo pipefail

usage="usage: $0 <registry>[/<prefix>] | --oci-layout <dir>"
case "${1:?${usage}}" in
  --oci-layout) mkdir -p "${2:?${usage}}" && target="$(realpath "$2")" && export LAYOUT=1 ;;
  *) target="${1%/}" ;;
esac

for dir in "${CHANNELS:-channels}"/*/*/; do
  [[ -f "${dir}/repodata.json" ]] || continue
  repo="${target}/$(basename "$(dirname "${dir}")")/$(basename "${dir}")"
  cd "${dir}"
  jq -r --arg repo "${repo}" '
    [(.packages // {} | to_entries[] | .value.media = "application/vnd.conda.package.v1"),
     (.["packages.conda"] // {} | to_entries[] | .value.media = "application/vnd.conda.package.v2")]
    | map(.value + {file: .key}) | group_by(.name)[]
    | ["\($repo)/\(.[0].name | sub("^_"; "zzz_"))"]
      + map("\("\(.version)-\(.build)" | gsub("\\+"; "__p__") | gsub("!"; "__e__") | gsub("="; "__eq__"))=\(.file):\(.media)")
    | join(" ")
  ' repodata.json | xargs -r -P "${PUBLISH_JOBS:-8}" -L 1 bash -ec \
    'for entry in "${@:2}"; do oras push ${LAYOUT:+--oci-layout} "$1:${entry%%=*}" "${entry#*=}" > /dev/null; done' _
  oras push ${LAYOUT:+"--oci-layout"} "${repo}/repodata.json:latest" repodata.json:application/vnd.conda.repodata.v1+json > /dev/null
  echo "${repo}"
  cd - > /dev/null
done

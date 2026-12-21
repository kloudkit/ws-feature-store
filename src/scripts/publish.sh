#!/usr/bin/env bash
set -euo pipefail

usage="usage: $0 <registry>[/<prefix>] | --oci-layout <dir>"
case "${1:?${usage}}" in
  --oci-layout) mkdir -p "${2:?${usage}}" && TARGET="$(realpath "$2")" && LAYOUT=1 ;;
  *) TARGET="${1%/}" LAYOUT="" ;;
esac
export LAYOUT TARGET

push() {
  local repo="$1" entry
  for entry in "${@:2}"; do
    oras push ${LAYOUT:+"--oci-layout"} "${TARGET}/${repo}:${entry%%=*}" "${entry#*=}" > /dev/null
  done
  echo "${repo}: $(($# - 1))"
}
export -f push

for dir in "${CHANNELS:-channels}"/*/*/; do
  [[ -f "${dir}/repodata.json" ]] || continue
  cd "${dir}"
  prefix="$(basename "$(dirname "${dir}")")/$(basename "${dir}")"
  jq -r --arg prefix "${prefix}" '
    [(.packages // {} | to_entries[] | .value.media = "application/vnd.conda.package.v1"),
     (.["packages.conda"] // {} | to_entries[] | .value.media = "application/vnd.conda.package.v2")]
    | map(.value + {file: .key}) | group_by(.name)[]
    | ["\($prefix)/\(.[0].name | sub("^_"; "zzz_"))"]
      + map("\("\(.version)-\(.build)" | gsub("\\+"; "__p__") | gsub("!"; "__e__") | gsub("="; "__eq__"))=\(.file):\(.media)")
    | join(" ")
  ' repodata.json | xargs -r -P "${PUBLISH_JOBS:-8}" -L 1 bash -ec 'push "$@"' _
  push "${prefix}/repodata.json" "latest=repodata.json:application/vnd.conda.repodata.v1+json"
  cd - > /dev/null
done

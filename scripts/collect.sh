#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
store="${STORE:-store.yaml}"
root="${PWD}"
subdirs=(linux-64 linux-aarch64 noarch)
forge=channels/conda-forge

for dir in output channels/kloudkit "${forge}"; do
  for subdir in "${subdirs[@]}"; do
    mkdir -p "${dir}/${subdir}"
  done
done
mkdir -p lock
rattler-index fs --force output

{
  cat <<TOML
[workspace]
name = "store"
channels = ["file://${root}/output", "conda-forge"]
platforms = ["linux-64", "linux-aarch64"]
channel-priority = "strict"

TOML
  yq -o json "${store}" | jq -r '
    def slug: gsub("[^a-z0-9]+"; "-");
    def envs($name; $dep; $lines):
      if ($lines | length) == 0 then {env: $name, deps: {($name): "*"}}
      else $lines[] | {env: "\($name)-\(slug)", deps: ({($name): "*"} + {($dep // $name): "\(.).*"})}
      end;
    ."conda-forge" as $forge
    | [
        ($forge // {} | to_entries[] | envs(.key; null; .value)),
        (.kloudkit // {} | to_entries[]
          | (.value.depends // (if (.value.recipe // "") | startswith("php-") then "php" else null end)) as $dep
          | envs(.key; $dep;
              if .value.recipe == "php-gd" then [.value.version | split(".")[:2] | join(".")]
              elif $dep then $forge[$dep] // []
              else [] end))
      ]
    | (map("[feature.\(.env).dependencies]\n"
        + (.deps | to_entries | map("\(.key) = \"\(.value)\"") | join("\n")) + "\n")
       | join("\n")),
      "[environments]",
      (.[] | "\(.env) = { features = [\"\(.env)\"], no-default-feature = true }")
  '
} > lock/pixi.toml

pixi lock --manifest-path lock/pixi.toml

yq -o json '.packages' lock/pixi.lock | jq -r '
  .[] | .conda // empty
  | select(startswith("https://conda.anaconda.org/conda-forge/"))
' > lock/urls.txt
yq -o json '.packages' lock/pixi.lock | jq -r '
  .[] | select(.conda // "" | startswith("https://conda.anaconda.org/conda-forge/"))
  | "\(.sha256)  \(.conda | split("/")[-2:] | join("/"))"
' > lock/sha256.txt
cut -d' ' -f3 lock/sha256.txt | sort > lock/expected.txt

(cd "${forge}" && find . -mindepth 2 -type f \( -name '*.conda' -o -name '*.tar.bz2' \) -printf '%P\n') \
  | sort | comm -23 - lock/expected.txt | sed "s|^|${forge}/|" | xargs -r rm -f

fetch() {
  local url="$1" dest="${forge}/${1#https://conda.anaconda.org/conda-forge/}"
  [[ -f "${dest}" ]] && return
  curl -fsSL --retry 5 --retry-all-errors -o "${dest}.part" "${url}" \
    && mv "${dest}.part" "${dest}"
}
export -f fetch
export forge
xargs -P "${COLLECT_JOBS:-8}" -I{} bash -c 'fetch "$@"' _ {} < lock/urls.txt

(cd "${forge}" && sha256sum --quiet -c "${root}/lock/sha256.txt")
(cd "${forge}" && find . -mindepth 2 -type f \( -name '*.conda' -o -name '*.tar.bz2' \) -printf '%P\n') \
  | sort | diff -u lock/expected.txt - \
  || { echo "downloaded files differ from lock/pixi.lock" >&2; exit 1; }

for subdir in "${subdirs[@]}"; do
  rm -f "channels/kloudkit/${subdir}"/*.conda
  find "output/${subdir}" -maxdepth 1 -name '*.conda' -exec cp {} "channels/kloudkit/${subdir}/" \;
done

rattler-index fs --force channels/kloudkit
rattler-index fs --force "${forge}"

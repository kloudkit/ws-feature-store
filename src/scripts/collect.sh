#!/usr/bin/env bash
set -euo pipefail

forge=channels/conda-forge
cdn=https://conda.anaconda.org/conda-forge

mkdir -p lock "${forge}"
rattler-index fs --force output

cp src/lock.toml lock/pixi.toml
yq -o json "${STORE:-src/store.yaml}" | jq '
  def slug: gsub("[^a-z0-9]+"; "-");
  def envs($name; $spec; $dep; $lines):
    if ($lines | length) == 0 then {env: $name, deps: {($name): $spec}}
    else $lines[] | {env: "\($name)-\(slug)", deps: ({($name): $spec} + {($dep // $name): "\(.).*"})}
    end;
  ."conda-forge" as $forge
  | [
      ($forge // {} | to_entries[] | envs(.key; "*"; null; .value)),
      (.kloudkit // {} | to_entries[]
        | (.value.depends // (if (.value.recipe // "") | startswith("php-") then "php" else null end)) as $dep
        | envs(.key; {version: "*", channel: "../output"}; $dep;
            if .value.recipe == "php-gd" then [.value.version | split(".")[:2] | join(".")]
            elif $dep then $forge[$dep] // []
            else [] end))
    ]
  | {feature: map({(.env): {dependencies: .deps}}) | add,
     environments: map({(.env): {features: [.env], "no-default-feature": true}}) | add}
' | yq -p json -o toml >> lock/pixi.toml

rm -f lock/pixi.lock
pixi lock --manifest-path lock/pixi.toml

yq -o json '.packages' lock/pixi.lock > lock/packages.json
jq -r --arg cdn "${cdn}/" '.[] | select(.conda // "" | startswith($cdn)) | "\(.sha256)  \(.conda | ltrimstr($cdn))"' \
  lock/packages.json > lock/sha256.txt
cut -d' ' -f3 lock/sha256.txt | sort > lock/expected.txt

downloaded() {
  (cd "${forge}" && find . -mindepth 2 -type f \( -name '*.conda' -o -name '*.tar.bz2' \) -printf '%P\n' | sort)
}

downloaded | comm -23 - lock/expected.txt | sed "s|^|${forge}/|" | xargs -r rm -f
comm -13 <(downloaded) lock/expected.txt | xargs -r -P "${COLLECT_JOBS:-8}" -I{} \
  curl -fsSL --retry 5 --retry-all-errors --create-dirs -o "${forge}/{}" "${cdn}/{}"
(cd "${forge}" && sha256sum --quiet -c) < lock/sha256.txt

rm -rf channels/kloudkit
jq -r '.[] | .conda // empty | select(startswith("/"))' lock/packages.json | sort -u \
  | xargs rattler-build publish --to "file://${PWD}/channels/kloudkit"
rattler-index fs --force --repodata-patch "$(grep -o '[^/]*repodata-patches[^/]*$' lock/expected.txt)" "${forge}"

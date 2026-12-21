#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
host="${1:?usage: $0 <host> [<ca.crt>]}"
ca="${2:-}"
api="https://${host}/v2"
accept="Accept: application/vnd.oci.image.manifest.v1+json"
work="${CHECK_DIR:-$(mktemp -d)}"
trap 'rm -rf "${work}"' EXIT
mkdir -p "${work}/lock" "${work}/repodata"
export PIXI_HOME="${work}/home"

if [[ -n "${ca}" ]]; then
  sudo cp "${ca}" /usr/local/share/ca-certificates/feature-store.crt
  sudo update-ca-certificates > /dev/null
fi

curl -fsS --retry 30 --retry-connrefused --retry-delay 1 -o /dev/null "${api}/"

manifest() {
  curl -fsS --retry 3 -o /dev/null -H "${accept}" "${api}/$1/manifests/$2" \
    || { echo "missing: $1:$2" >&2; return 1; }
}
export -f manifest
export api accept

for channel in kloudkit conda-forge; do
  for subdir in linux-64 linux-aarch64 noarch; do
    repo="${channel}/${subdir}/repodata.json"
    digest="$(curl -fsS -H "${accept}" "${api}/${repo}/manifests/latest" | jq -r '.layers[0].digest')"
    curl -fsSL -o "${work}/repodata/${channel}-${subdir}.json" "${api}/${repo}/blobs/${digest}"

    jq -r -L src/scripts --arg prefix "${channel}/${subdir}" \
      'include "oci"; oci_records[] | "\($prefix)/\(oci_name) \(oci_tag)"' \
      "${work}/repodata/${channel}-${subdir}.json" \
      | xargs -r -P 16 -L 1 bash -c 'manifest "$@"' _
    echo "${channel}/${subdir}: $(jq -L src/scripts 'include "oci"; oci_records | length' \
      "${work}/repodata/${channel}-${subdir}.json") manifests"
  done
done

mkdir -p "${PIXI_HOME}"
cat > "${PIXI_HOME}/config.toml" <<TOML
default-channels = ["oci://${host}/kloudkit", "oci://${host}/conda-forge"]
tls-root-certs = "system"
TOML

sed "s|^channels = .*|channels = [\"oci://${host}/kloudkit\", \"oci://${host}/conda-forge\"]|" \
  lock/pixi.toml > "${work}/lock/pixi.toml"
pixi lock --manifest-path "${work}/lock/pixi.toml"

if [[ "$(uname -m)" == x86_64 ]]; then
  pixi install --all --manifest-path "${work}/lock/pixi.toml"
fi

pixi global install gh
"${PIXI_HOME}/bin/gh" --version

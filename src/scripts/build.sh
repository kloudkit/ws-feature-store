#!/usr/bin/env bash
set -euo pipefail

store="${STORE:-src/store.yaml}"
rattler-build build --experimental --recipe-dir src/recipes --test native \
  --variant "name=$(yq '.kloudkit | with_entries(select(.value.recipe == null)) | keys | join(",")' "${store}")" \
  --variant "php=$(yq '."conda-forge".php | join(",")' "${store}")" "$@"

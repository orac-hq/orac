#!/usr/bin/env bash
# Puts the images of one version into a registry under one name, so each processor gets its own.
#
#   packaging/publish.sh <folder> <name> <version>     eg images ghcr.io/builtwith-orac/orac 1.0.0
#
# The folder has a file from `docker save` for each processor. A version that is there already stays as it is: under one
# version, everybody gets the same bytes for good. At the end it prints `digest=<the checksum>`, for the signature.
# It needs Podman and Skopeo, and a login at the registry. `TLS=--tls-verify=false` is for the registry of a test.

set -euo pipefail
shopt -s globstar nullglob
folder=${1:?which folder?} name=${2:?which name?} version=${3:?which version?}
list=orac-list-$version
tls=(${TLS:+"$TLS"})

fail() {
  echo "publish: $1" >&2
  exit 1
}

# Prints the checksum of this version in the registry, or nothing when the version is not there.
digest() {
  local answer
  if answer=$(skopeo inspect "${tls[@]}" --format '{{.Digest}}' "docker://$name:$version" 2>&1); then
    echo "$answer"
  # A registry can say `denied` of a name that has no image yet. When that is about the login, the push says so too.
  elif [[ $answer != *"manifest unknown"* && $answer != *"name unknown"* && $answer != *denied* ]]; then
    fail "the registry does not say if $version is there: $answer"
  fi
}

checksum=$(digest)
if [[ -z $checksum ]]; then
  images=("$folder"/**/*.tar)
  ((${#images[@]} > 1)) || fail "$folder has ${#images[@]} images, and each processor needs one"
  podman manifest rm "$list" >/dev/null 2>&1 || true
  podman manifest create "$list" >/dev/null
  for image in "${images[@]}"; do podman manifest add "$list" "docker-archive:$image" >/dev/null; done
  podman manifest push "${tls[@]}" --quiet --all --format v2s2 "$list" "docker://$name:$version" >&2
  podman manifest rm "$list" >/dev/null
  checksum=$(digest)
fi
[[ -n $checksum ]] || fail "$version is not there after the push"
# A person who names no version gets this one.
skopeo copy "${tls[@]}" --quiet --all "docker://$name@$checksum" "docker://$name:latest" >&2
echo "digest=$checksum"

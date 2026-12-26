#!/usr/bin/env zsh
# Proves `bin/devbin publish`, packaging/publish.sh and test/app-folder.zsh, in a copy of this repo that it deletes at the
# end. The copy sends to a folder on this computer, and small programs stand in for GitHub and for its registry.

setopt no_unset pipe_fail
readonly here=${0:A:h:h}
readonly folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
integer wrong=0

# No setting of the person who runs this may change what it proves.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Ada GIT_AUTHOR_EMAIL=ada@example.org GIT_COMMITTER_NAME=Ada GIT_COMMITTER_EMAIL=ada@example.org
unset DEVBIN_RELEASE_TARGET_TAG

says() {
  if [[ $1 == yes ]]; then print -r -- "ok    $2"; else print -r -- "WRONG $2"; wrong+=1; fi
}
# passes <what> <the words it must print> <command ...>, and refused, which must also fail
passes() {
  local what=$1 words=$2 answer=no
  shift 2
  if "$@" >$folder/out 2>&1 && grep -q -F -- "$words" $folder/out; then answer=yes; fi
  says $answer $what
  [[ $answer == yes ]] || sed 's/^/        /' $folder/out
}
refused() {
  local what=$1 words=$2 answer=no
  shift 2
  if ! "$@" >$folder/out 2>&1 && grep -q -F -- "$words" $folder/out; then answer=yes; fi
  says $answer $what
  [[ $answer == yes ]] || sed 's/^/        /' $folder/out
}

# GitHub says what is in these files: one line for each question about the run, and if the repo is private.
mkdir $folder/bin $folder/github
cat >$folder/bin/gh <<'GH'
#!/bin/sh
case "$1" in
run)
  head -n 1 "$GITHUB_SAYS/runs"
  [ "$(wc -l <"$GITHUB_SAYS/runs")" -lt 2 ] || sed -i.bak 1d "$GITHUB_SAYS/runs"
  ;;
repo) cat "$GITHUB_SAYS/private" ;;
esac
GH
# The registry gives everybody a token, and a list of processors when the image is there.
cat >$folder/bin/curl <<'CURL'
#!/bin/sh
for address; do :; done
case "$address" in
*/token*) echo '{"token":"made-up"}' ;;
*/manifests/*) cat "$GITHUB_SAYS/image-${address##*/}" ;;
esac
CURL
# These two know the registry with a login. It says one line for each question about a version, and `sent` has what it got.
cat >$folder/bin/skopeo <<'SKOPEO'
#!/bin/sh
case "$1" in
inspect)
  answer=$(head -n 1 "$GITHUB_SAYS/registry")
  sed -i.bak 1d "$GITHUB_SAYS/registry"
  case "$answer" in
  sha256:*) echo "$answer" ;;
  *) echo "reading manifest: $answer" >&2 && exit 1 ;;
  esac
  ;;
copy) echo latest >>"$GITHUB_SAYS/sent" ;;
esac
SKOPEO
cat >$folder/bin/podman <<'PODMAN'
#!/bin/sh
case "$2" in
add) echo "${4##*/}" >>"$GITHUB_SAYS/sent" ;;
push) echo version >>"$GITHUB_SAYS/sent" ;;
esac
PODMAN
chmod +x $folder/bin/*
export GITHUB_SAYS=$folder/github PATH=$folder/bin:$PATH ORAC_PUBLISH_LOOKS_EACH=0
both() { print '{"manifests":[{"platform":{"architecture":"arm64"}},{"platform":{"architecture":"amd64"}}]}' }

git clone --quiet --bare $here $folder/origin
git -c advice.detachedHead=false clone --quiet $folder/origin $folder/repo
# All that follows deletes, commits and pushes. So it goes on only in the copy, eg not when the disk is full and there is none.
cd $folder/repo && [[ $(git remote get-url origin) == $folder/origin ]] || exit 1
# GitHub tries a pull request on no branch at all.
git checkout --quiet -B main
# What is not in a commit yet is a part of the test too.
git -C $here diff --binary HEAD | git apply --index --allow-empty
(cd $here && git ls-files -o --exclude-standard -z | tar --null -T - -cf -) | tar -xf -
git tag | xargs git tag -d >/dev/null
git rm -rq --ignore-unmatch orac repository.yaml
git add -A
git commit --quiet --allow-empty -m "What is here"
git push --quiet --force --prune origin '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'
git branch --quiet --set-upstream-to origin/main

# release <version>: what `bin/devbin release` has done before its last step
release() {
  sed -i.bak -E "s/^( +version: )\"[^\"]+\",/\1\"$1\",/" mix.exs
  sed -i.bak "s/^# Changelog$/# Changelog\n\n## [$1] - 2026-01-01\n\nWhat is new in $1./" CHANGELOG.md
  rm -f mix.exs.bak CHANGELOG.md.bak
  git commit --quiet --all -m "release: v$1" -m "(C) ada@example.org"
  git tag -a -m "$1" v$1
  git push --quiet origin main v$1
  print '7 in_progress \n7 in_progress \n7 completed success' >$folder/github/runs
}
offered() { git -C $folder/origin show main:orac/config.yaml 2>/dev/null | sed -n 's/^version: //p' }
is() { if [[ $1 == $2 ]]; then says yes $3; else says no "$3: it is '$1'"; fi }

print false >$folder/github/private
passes "with no release, there is no folder for Home Assistant" "no release yet" test/app-folder.zsh

release 7.0.0
passes "the release commit itself has none either" "no release yet" test/app-folder.zsh
print '7 completed failure' >$folder/github/runs
refused "an image that GitHub did not finish stops it" "gh run rerun 7" bin/devbin publish
print '7 completed success' >$folder/github/runs
refused "an image that is not there stops it" "without a login" bin/devbin publish
print '{"manifests":[{"platform":{"architecture":"arm64"}}]}' >$folder/github/image-7.0.0
refused "an image for one processor alone stops it" "without a login" bin/devbin publish
is "$(offered)" "" "so Home Assistant still offers nothing"

release_run() { print '7 in_progress \n7 completed success' >$folder/github/runs }
release_run
both >$folder/github/image-7.0.0
passes "with the image there, it offers the version" "now offers Orac 7.0.0" bin/devbin publish
is "$(offered)" 7.0.0 "Home Assistant reads 7.0.0"
git pull --quiet --ff-only
is "$(git log -1 --format=%B | sed -n '1p;$!d')" "Offer Orac 7.0.0 to each Home Assistant" "one commit says it"
is "$(git log -1 --format=%B | sed '/^$/d' | tail -n 1)" "(C) ada@example.org" "and it ends as the commit of the release"
is "$(git diff --name-only HEAD^ | cut -d/ -f1 | sort -u | xargs)" "orac repository.yaml" "it changes nothing else"
passes "the check knows this folder" "the app of v7.0.0" test/app-folder.zsh

before=$(git -C $folder/origin rev-parse main)
release_run
passes "a second run does nothing twice" "already" bin/devbin publish
is "$(git -C $folder/origin rev-parse main)" $before "main is the same"

print "one more line" >>orac/DOCS.md
git commit --quiet --all -m "Change the folder by hand"
refused "a change by hand is refused" "Only bin/devbin publish" test/app-folder.zsh
git reset --quiet --hard HEAD^
git rm -rq orac
git commit --quiet -m "Take the folder away by hand"
refused "taking the folder away is refused too" "Only bin/devbin publish" test/app-folder.zsh
git reset --quiet --hard HEAD^

release 7.1.0
passes "a new release keeps the old folder until its image is there" "the app of v7.0.0" test/app-folder.zsh
is "$(offered)" 7.0.0 "Home Assistant still reads 7.0.0"
print true >$folder/github/private
passes "a private repo has a private image" "only a person with a login" bin/devbin publish
is "$(offered)" 7.1.0 "Home Assistant reads 7.1.0"
git pull --quiet --ff-only
passes "the check knows this folder too" "the app of v7.1.0" test/app-folder.zsh
is "$(git worktree list | wc -l | tr -d ' ')" 1 "nothing is left behind"

# The images get their version at GitHub, with a login. says_of_version has the answers of the registry, one after the other.
mkdir -p $folder/images/one $folder/images/two
: >$folder/images/one/arm.tar >$folder/images/two/intel.tar
says_of_version() { print -l -- $@ >$folder/github/registry && : >$folder/github/sent }
give_version() { packaging/publish.sh $folder/images example.org/orac 7.2.0 }
sent() { xargs <$folder/github/sent }
for answer in "manifest unknown" "name unknown" "denied: requested access to the resource is denied"; do
  says_of_version $answer sha256:7
  passes "with the answer '${answer%%:*}', the version is new" "digest=sha256:7" give_version
  is "$(sent)" "arm.tar intel.tar version latest" "and both images get it"
done
says_of_version denied denied
refused "a version that is not there after the push stops it" "not there after the push" give_version
says_of_version sha256:7
passes "a version that is there" "digest=sha256:7" give_version
is "$(sent)" latest "stays as it is"
says_of_version "i/o timeout" sha256:7
refused "a registry that does not answer stops it" "does not say if 7.2.0 is there" give_version
is "$(sent)" "" "and it gets nothing"

if ((wrong > 0)); then
  print "publish: $wrong wrong"
  exit 1
fi
print "publish: all right"

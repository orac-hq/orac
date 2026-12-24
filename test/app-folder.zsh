#!/usr/bin/env zsh
# Home Assistant reads the folder orac and repository.yaml, at the top of this repo. Only `bin/devbin publish` changes them,
# after each release. This checks that they are what the newest release makes. Without a release, they are not there.
#
# A release puts them in with a commit of its own, right after the tag. So this looks for a tag before the last commit.

setopt err_exit no_unset pipe_fail
cd ${0:A:h:h}
readonly work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
wrong() {
  print -ru2 -- "app-folder: $1"
  exit 1
}

if ! tag=$(git describe --tags --abbrev=0 --match 'v*' HEAD^ 2>/dev/null); then
  [[ ! -e orac && ! -e repository.yaml ]] || wrong "there is no release yet, so take away orac and repository.yaml"
  print "app-folder: there is no release yet"
  exit
fi
mkdir $work/tag $work/here
git archive $tag | tar -x -C $work/tag
(cd $work/tag && bin/devbin app >/dev/null)
for name in orac repository.yaml; do [[ ! -e $name ]] || cp -R $name $work/here/; done
diff -r $work/tag/dist/app $work/here || wrong "orac and repository.yaml are not what $tag makes. Only bin/devbin publish changes them"
print "app-folder: it is the app of $tag"

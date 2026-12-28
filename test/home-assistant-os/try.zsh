#!/usr/bin/env zsh
# Tries an image of Orac in a real Home Assistant OS: the install, the update from the release before, and the way back.
#
#   test/home-assistant-os/try.zsh <image>     eg orac:latest, from `bin/devbin image`
#
# `MACHINE=<command>` runs a line as root in that Home Assistant OS. Take one that is there for tests alone. With none, it
# is the one that `test/home-assistant-os/machine.zsh start` makes. `CONTAINERS=<command>` is as for `bin/devbin image`.

setopt err_exit no_unset pipe_fail
readonly here=${0:A:h} root=${0:A:h:h:h}
readonly image=${1:?which image? eg orac:latest}
readonly folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
typeset -a containers=(${=CONTAINERS:-$(whence docker || whence podman)})
typeset -a machine=(${=MACHINE:-$here/machine.zsh run})
readonly registry=docker.io/library/registry:2@sha256:a3d8aaa63ed8681a604f1dea0aa03f100d5895b6a58ace528858a7b332415373

cd $root
bin/devbin app
version_in() { sed -n 's/^version: //p' $1 }
new=$(version_in dist/app/orac/config.yaml)
cp -R dist/app/orac $folder/new
# The folder at the top of the repo is the one that each house has now. Before the first release there is none, and then
# the same Orac under an older version stands in.
if [[ -d orac ]]; then
  readonly old=$(version_in orac/config.yaml)
  old_image=$(sed -n 's/^image: //p' orac/config.yaml):$old
  cp -R orac $folder/old
  $containers pull --quiet $old_image >/dev/null
else
  readonly old=0.0.1 old_image=$image
  cp -R $folder/new $folder/old
fi
# Between two releases, main has the version of the last one, and each house has that already. So this Orac takes the next
# number here, as a release would give it. Then the update is the one that each house gets.
if [[ $new == $old ]]; then new=${new%.*}.$((${new##*.} + 1)); fi
readonly new

# Home Assistant fetches an image from a registry, so the machine gets one of its own. Nothing goes out of it.
$machine "docker inspect orac-registry >/dev/null 2>&1 || docker run -d --name orac-registry -p 127.0.0.1:5000:5000 $registry >/dev/null"
for which in old new; do
  version=${(P)which}
  if [[ $which == old ]]; then from=$old_image; else from=$image; fi
  sed -i.bak -e "s|^version: .*|version: $version|" -e 's|^image: .*|image: localhost:5000/orac|' $folder/$which/config.yaml
  rm $folder/$which/config.yaml.bak
  $containers tag $from orac-test:$version
  $containers save orac-test:$version | $machine "docker load --quiet >/dev/null"
  $containers rmi orac-test:$version >/dev/null
  # Podman puts a name of its own in front.
  $machine "for name in orac-test localhost/orac-test; do docker tag \$name:$version localhost:5000/orac:$version 2>/dev/null && docker rmi \$name:$version >/dev/null; done
    docker push --quiet localhost:5000/orac:$version >/dev/null && docker rmi localhost:5000/orac:$version >/dev/null"
  COPYFILE_DISABLE=1 tar -C $folder/$which -cf - . | $machine "rm -rf /mnt/data/orac-test/$version && mkdir -p /mnt/data/orac-test/$version && tar -C /mnt/data/orac-test/$version -xf - 2>/dev/null"
done
$machine "cat >/tmp/steps.sh" <$here/steps.sh
$machine "sh /tmp/steps.sh $old $new"

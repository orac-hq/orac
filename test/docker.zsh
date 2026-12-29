#!/usr/bin/env zsh
# Does what docs/docker.md says: starts Orac with the compose.yaml of that page, and later with the two lines for Claude.
# It also asks at the port of the voice, as this computer and as another one.
#
#   test/docker.zsh <port> <image>     an image from `bin/devbin image`, eg orac:latest
#
# It changes only what the page tells a person to change, and the image and the port. No Home Assistant is there, so Orac
# says that it cannot reach the one in the file. It needs Linux, and Docker with Compose.

setopt no_unset pipe_fail
zmodload zsh/net/tcp
readonly here=${0:A:h:h}
readonly port=${1:?which port?} image=${2:?which image? eg orac:latest}
readonly url=http://localhost:$port folder=$(mktemp -d)
# Nobody has this address.
readonly home_assistant=http://192.0.2.1:8123
typeset -a compose=(docker compose --project-name orac-test --project-directory $folder)
integer wrong=0

finish() {
  $compose down >/dev/null 2>&1
  # What Orac wrote belongs to root.
  docker run --rm --volume $folder:/folder --entrypoint rm $image -rf /folder/orac
  rm -rf "$folder"
}
trap finish EXIT

right() { if (( $1 )); then print -r -- "WRONG $2"; wrong+=1; else print -r -- "ok    $2"; fi }
change() {
  grep -q -F -- "$1" $folder/compose.yaml
  right $? "the lines on the page have $1"
  sed -i "s|$1|$2|" $folder/compose.yaml
}
start() {
  $compose up --detach >$folder/log 2>&1 || { cat $folder/log; return 1 }
  repeat 60; do
    if curl -fsS --location --cookie $folder/cookies --cookie-jar $folder/cookies -o $folder/page $url/ 2>/dev/null; then return; fi
    sleep 1
  done
  $compose logs
  return 1
}
# In a pipe, grep would stop at its first find, and the program that writes the log would fail. With pipe_fail, that looks as if
# the text was not there. So grep gets the whole log as a text.
says() { repeat 10; do if grep -q -- "$1" <<<"$($compose logs 2>/dev/null)"; then return; fi; sleep 1; done; return 1 }
setting() { $compose exec -T orac /opt/orac/bin/orac eval "{:ok, it} = Orac.Settings.read(\"$1\"); IO.write(it)" }
signing_key() { $compose exec -T orac sha256sum /data/signing_key }

# The port of the voice has no sign-in, so Orac looks where a connection comes from. One to this computer's own address in
# the network comes from that address, so for Orac it is another computer.
readonly own=$(hostname -I | cut -d ' ' -f 1)
answer() {
  local line=
  ztcp $1 10460 2>/dev/null || return 1
  print -u $REPLY '{"type": "describe"}'
  read -t 5 -u $REPLY line
  ztcp -c $REPLY
  print -r -- $line
}
speaks() { repeat 10; do if [[ $(answer $1) == *'"info"'* ]]; then return; fi; sleep 1; done; return 1 }

# The first block of YAML on the page. It stands in a list, so each line has three spaces in front.
sed -n '/^ *```yaml$/,/^ *```$/p; /^ *```$/q' $here/docs/docker.md | sed -e '/```/d' -e 's/^   //' >$folder/compose.yaml
change ghcr.io/orac-hq/orac:latest $image
change http://localhost:8123 $home_assistant
change /PATH_TO_YOUR_CONFIG $folder
sed -i "s|^\( *\)TZ: .*|&\n\1PORT: \"$port\"|" $folder/compose.yaml

if curl -s -o /dev/null $url/; then print -u2 "docker: something else answers on port $port"; exit 1; fi
start
right $? 'Orac starts with them'
grep -q 'Sign in with Home Assistant' $folder/page
right $? 'its page asks for the sign-in'
token=$(grep -oE '<input[^>]*name="_csrf_token"[^>]*>' $folder/page | sed -E 's/.*value="([^"]*)".*/\1/')
curl -fsS --location --cookie $folder/cookies --cookie-jar $folder/cookies --header "origin: $url" \
  --data-urlencode "_csrf_token=$token" -o $folder/page $url/sign-in
grep -q "Orac cannot reach Home Assistant at $home_assistant" $folder/page
right $? 'the button asks for the Home Assistant in the file'
version=$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}' $image)
asks=$(sed -n 's/^docker compose exec orac \(.* version\)$/\1/p' $here/docs/docker.md)
[[ $($compose exec -T orac ${=asks}) == "orac $version" ]]
right $? 'the command on the page says its version'

sudo=(); if (( EUID )); then sudo=(sudo); fi
$sudo mkdir $folder/orac/config
$sudo cp -R $here/priv/made-up-house/home $folder/orac/config/
says 'The files of the house are in /data/config\. Files: [1-9][0-9]*, mistakes: 0'
right $? 'Orac reads the files in orac/config'

speaks localhost
right $? 'this computer gets in at the port of the voice'
[[ -z $(answer $own) ]] && says "So $own got no answer"
right $? 'another computer does not, because it is not the one in the file'

# The page shows the two lines for Claude below the time zone.
before=$(signing_key)
sed -n 's/^ *\(ORAC_CLAUDE_.*\)/      \1/p' $here/docs/docker.md | sed 's/<your key>/sk-ant-made-up/' >$folder/claude
sed -i "/^ *TZ:/r $folder/claude" $folder/compose.yaml
start
right $? 'Orac starts with the two lines for Claude'
[[ $(setting claude_key) == sk-ant-made-up && $(setting claude_limit) == 2 ]]
right $? 'it has the key and the limit'
[[ -n $before && $(signing_key) == $before ]]
right $? 'and it still has what it keeps for itself'

sed -i "s|$home_assistant|http://localhost:8123|" $folder/compose.yaml
start
right $? 'Orac starts with Home Assistant on this computer, as on the page'
speaks localhost
right $? 'this computer gets in at the port of the voice'
! ztcp $own 10460 2>/dev/null
right $? 'and for another computer, the port is not there'

if (( wrong )); then
  print "docker: $wrong wrong"
  exit 1
fi
print 'docker: all right'

#!/usr/bin/env zsh
# Starts an Orac that is ready for a person. Then it opens the page and each file that the page asks for.
#
#   test/release.zsh [port]             dist/orac from `bin/devbin build`, with only what every computer has
#   test/release.zsh <port> <image>     an image from `bin/devbin image`, eg orac:0.1.0
#
# For an image it needs Docker or Podman. `CONTAINERS=<command>` names another one, as for `bin/devbin image`.

setopt no_unset pipe_fail
readonly here=${0:A:h:h}
readonly port=${1:-4655} image=${2:-}
readonly url=http://localhost:$port
readonly folder=$(mktemp -d)
typeset -a containers=(${=CONTAINERS:-$(whence docker || whence podman)})
integer wrong=0 orac=0
container=

finish() {
  if (( orac )); then kill $orac; wait $orac; fi 2>/dev/null
  if [[ -n $container ]]; then $containers rm --force $container >/dev/null; fi
  rm -rf "$folder"
}
trap finish EXIT

if curl -s -o /dev/null "$url/"; then print -u2 "release: something else answers on port $port"; exit 1; fi

if [[ -n $image ]]; then
  container=$($containers run --detach --publish $port:4650 $image) || exit 1
  runs() { [[ $($containers inspect --format '{{.State.Running}}' $container) == true ]] }
  says() { $containers logs $container 2>&1 }
else
  env -i PATH=/usr/bin:/bin HOME="$folder" PORT=$port "$here/dist/orac" >"$folder/log" 2>&1 &
  orac=$!
  runs() { kill -0 $orac 2>/dev/null }
  says() { cat "$folder/log" }
fi

comes() {
  repeat 60; do
    curl -fsS -o "$folder/page" "$url/" 2>/dev/null && return
    runs || return
    sleep 1
  done
  return 1
}
if ! comes; then
  print 'release: no page. Orac says:'
  says
  exit 1
fi

right() { if (( $1 )); then print -r -- "WRONG $2"; wrong+=1; else print -r -- "ok    $2"; fi }
opens() {
  local kind
  kind=$(curl -fsS -o "$folder/file" -w '%{content_type}' "$url$1")
  right $? "$1  $kind"
}

# Each page of an empty house has the words `Made-up house` too, so look for a tile.
grep -q 'Watch TV' "$folder/page"
right $? 'the page shows a room of the made-up house'
typeset -aU files=(${(f)"$(grep -oE '(href|src)="/[^"]*"' "$folder/page" | cut -d'"' -f2)"})
for file in $files; do
  opens $file
  case $file in
    *.css*) for more in ${(f)"$(grep -oE 'url\("?/[^")]*' "$folder/file" | sed -E 's/^url\("?//')"}; do opens $more; done ;;
    *.webmanifest*) for more in ${(f)"$(grep -oE '"src": *"[^"]*"' "$folder/file" | cut -d'"' -f4)"}; do opens $more; done ;;
  esac
done
# Some browsers ask for these by themselves.
for file in /favicon.ico /apple-touch-icon.png; do opens $file; done

# Info has the first letters of the commit that Orac is from, and the label of an image has the commit too. With a change
# that is in no commit, neither has one. At GitHub, there is no such change.
opens /info
info=$(sed -nE 's/.*id="commit"[^>]*>([^<]*).*/\1/p' "$folder/file")
if [[ -n $image ]]; then
  label=$($containers inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' $container)
  [[ $info == ${label[1,7]} ]]
  right $? "Info has the commit on the label of the image: ${label:-none}"
fi
if [[ -n ${CI:-} ]]; then
  [[ $info == $(git -C "$here" rev-parse HEAD | cut -c 1-7) ]]
  right $? 'Info has the commit of these files'
fi

if [[ -n $image ]]; then
  $containers exec $container /opt/orac/answers
  right $? 'the health check says that Orac answers'
  # The limit for Claude is for one day of the house. The two places have 25 hours between them, so it is never the same
  # day in both.
  day() { $containers exec --env TZ=$1 $container /opt/orac/bin/orac eval 'IO.puts(Orac.Claude.Spending.date())' }
  [[ $(day Pacific/Kiritimati) > $(day Pacific/Niue) ]]
  right $? 'a day begins at midnight in the time zone of the house'
  # In some houses, Home Assistant has an old name for the time zone. Each clock here shows the same moment.
  clock() { $containers exec --env TZ=$1 $container /opt/orac/bin/orac eval 'IO.puts(Orac.Clock.at(~U[2031-02-28 12:00:00Z]))' }
  readonly india=$(clock Asia/Kolkata)
  [[ $(clock Asia/Calcutta) == $india && $india != $(clock UTC) ]]
  right $? 'the clock knows the old name of a time zone too'
  [[ -z $($containers exec $container find /usr/share/zoneinfo -xtype l) ]]
  right $? 'and each old name leads to a time zone'

  # docs/first-device.md gives this lamp another name, also in the made-up house, and its files are inside the image.
  $containers exec $container /opt/orac/bin/orac eval '
    alias Orac.Files.Folder
    house = Application.app_dir(:orac, "priv/made-up-house")
    lamp = "home/living-room/reading-lamp.device"
    {:ok, text} = Folder.read(house, lamp)
    :ok = Folder.change(house, lamp, text <> "name: Story Lamp\n", Folder.mark(text))'
  right $? 'Orac may change a file of the made-up house'
  has_the_name() { curl -fsS -o "$folder/room" "$url/devices/home/living-room" && grep -q 'Story Lamp' "$folder/room" }
  repeat 10; do has_the_name && break; sleep 1; done
  has_the_name
  right $? 'and the page has the new name of the lamp'

  # After ten seconds, Docker and Home Assistant end a container by force. Then the code is 137.
  $containers stop --time 10 $container >/dev/null
  [[ $($containers inspect --format '{{.State.ExitCode}}' $container) == 0 ]]
  right $? 'Orac stops by itself'
  # Ctrl+C in the terminal of `docker run` sends this signal, once.
  $containers start $container >/dev/null && comes && $containers kill --signal INT $container >/dev/null
  repeat 20; do runs || break; sleep 0.5; done
  [[ $($containers inspect --format '{{.State.Running}} {{.State.ExitCode}}' $container) == 'false 0' ]]
  right $? 'one Ctrl+C stops it too'
fi

if (( wrong )); then
  print "release: $wrong wrong"
  exit 1
fi
print 'release: all right'

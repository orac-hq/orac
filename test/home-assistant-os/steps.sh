#!/bin/sh
# What a person does with Orac in Home Assistant OS: install it, update it, and go back. try.zsh sends this into the machine
# and runs it there. Usage: steps.sh <old version> <new version>
set -u
old=$1 new=$2
app=local_orac
home=/mnt/data/supervisor
wrong=0

right() {
  if [ "$1" -eq 0 ]; then echo "ok    $2"; else
    echo "WRONG $2"
    wrong=$((wrong + 1))
  fi
}
is() { if [ "$1" = "$2" ]; then right 0 "$3"; else right 1 "$3: it is $1, and not $2"; fi; }
ask() { ha "$@" --raw-json --no-progress; }
about() { ask apps info "$app" | jq -r ".data | $1"; }
within() {
  seconds=$1
  shift
  while [ "$seconds" -gt 0 ]; do
    if "$@"; then return 0; fi
    seconds=$((seconds - 1))
    sleep 1
  done
  return 1
}

# The Home Assistant of a new machine first shows a page that says to wait, and fetches itself meanwhile.
ready() {
  [ "$(ask core info | jq -r '.data.version // "landingpage"')" != landingpage ] &&
    [ "$(ask jobs info | jq '[.data.jobs[] | select(.done | not)] | length')" = 0 ] &&
    [ "$(docker inspect homeassistant --format '{{.State.Running}}' 2>/dev/null)" = true ]
}

# The person sees this version in the store. The Supervisor asks the stores on the internet for news too, and on a slow
# network that takes longer than `ha` waits for an answer. So this asks once more, and then waits for the version.
offers() { [ "$(about .version_latest)" = "$1" ]; }
offer() {
  rm -rf "$home/apps/local/orac"
  cp -R "/mnt/data/orac-test/$1" "$home/apps/local/orac"
  ask store reload >/dev/null || ask store reload >/dev/null
  within 60 offers "$1"
}

runs() { [ "$(about .state)" = started ]; }
# Only the Supervisor may open the door of the sidebar.
page() {
  docker exec hassio_supervisor curl -fsS "http://$(about .ip_address):$(about .ingress_port)/" | grep -q '<title'
}
reads() { docker logs "app_$app" 2>&1 | grep -q 'The files of the house are in /config\.'; }
linked() { docker logs "app_$app" 2>&1 | grep -q 'The link to Home Assistant is up'; }
# So the kernel writes an open connection to the Supervisor: 172.30.32.2, port 80.
over_the_network() {
  cat "/proc/$(docker inspect "app_$app" --format '{{.State.Pid}}')/net/tcp"* | grep -q '02201EAC:0050 01'
}
works() {
  within 60 runs
  right $? "Orac runs"
  is "$(about .version)" "$1" "the version is $1"
  page
  right $? "its page opens in the sidebar"
  within 10 reads
  right $? "it reads the files of the house in its own folder of Home Assistant"
  within 30 linked
  right $? "it has its link to Home Assistant"
  ! over_the_network
  right $? "the link goes through the file of the Supervisor"
}
kept() {
  is "$(cat "$home/app_configs/$app/rooms/a-note")" "of a person" "a file of the person is the same"
  is "$(sha256sum <"$home/apps/data/$app/signing_key")" "$key" "the key of Orac is the same"
}

within 900 ready
right $? "Home Assistant is ready: $(ask core info | jq -r .data.version)"

echo "Install $old"
offer "$old"
ask apps install "$app" >/dev/null
ask apps start "$app" >/dev/null
works "$old"
is "$(about .ingress_panel)" true "Orac is in the sidebar"
is "$(about '.network["4650/tcp"]')" null "the port is closed"
mkdir -p "$home/app_configs/$app/rooms"
echo "of a person" >"$home/app_configs/$app/rooms/a-note"
key=$(sha256sum <"$home/apps/data/$app/signing_key")

echo "Update to $new"
offer "$new"
is "$(about .update_available)" true "Home Assistant offers $new"
ask apps update "$app" --backup >/dev/null
works "$new"
kept

echo "Go back to $old"
backup=$(ask backups | jq -r "[.data.backups[] | select(.name | contains(\"$app\"))] | sort_by(.date) | last | .slug")
echo "something else" >"$home/app_configs/$app/rooms/a-note"
ask backups restore "$backup" --app "$app" --homeassistant=false >/dev/null
works "$old"
kept
docker logs "app_$app" 2>&1 | grep '\[error\]'
right $((1 - $?)) "the log of Orac has no error"

ask apps uninstall "$app" >/dev/null
ask backups remove "$backup" >/dev/null
rm -rf "$home/apps/local/orac"
ask store reload >/dev/null
if [ "$wrong" -gt 0 ]; then
  echo "home-assistant-os: $wrong wrong"
  exit 1
fi
echo "home-assistant-os: all right"

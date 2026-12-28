#!/usr/bin/env zsh
# Tries the way back: this Orac writes each file that it writes without a real Home Assistant, and then the release before
# starts in the same folder. A person with Docker does that when they name the older image again. The older Orac has to read
# each file with no message, and it has to show what is new.
#
#   test/way-back.zsh <port> <image>     an image from `bin/devbin image`, eg orac:latest
#
# The release before is the one in the folder orac, because each house has that one now. A stand-in plays the devices of the
# made-up house. It needs Docker or Podman. `CONTAINERS=<command>` names another one, as for `bin/devbin image`.

setopt no_unset pipe_fail
readonly here=${0:A:h:h}
readonly port=${1:?which port?} image=${2:?which image? eg orac:latest}
readonly url=http://localhost:$port folder=$(mktemp -d)
readonly version=$(sed -n 's/^version: //p' $here/orac/config.yaml)
readonly before=$(sed -n 's/^image: //p' $here/orac/config.yaml):$version
typeset -a containers=(${=CONTAINERS:-$(whence docker || whence podman)})
typeset -a in_the_folder=(--volume $folder:/data --env ORAC_CONFIG=/data/config)
integer wrong=0
container=

finish() {
  if [[ -n $container ]]; then $containers rm --force $container >/dev/null; fi
  # What Orac wrote belongs to root.
  $containers run --rm --volume $folder:/folder --entrypoint rm $image -rf /folder/config
  $containers run --rm --volume $folder:/folder --entrypoint find $image /folder -type f -delete
  rm -rf "$folder"
}
trap finish EXIT

right() { if (( $1 )); then print -r -- "WRONG $2"; wrong+=1; else print -r -- "ok    $2"; fi }
start() {
  container=$($containers run --detach --publish $port:4650 $in_the_folder $1) || return 1
  repeat 60; do
    if curl -fsS -o $folder/page $url/ 2>/dev/null; then return; fi
    sleep 1
  done
  $containers logs $container
  return 1
}
stop() { $containers rm --force $container >/dev/null; container= }
log() { $containers logs $container 2>&1 }
shows() { curl -fsS --header 'x-orac-app: a test' -o $folder/page $url$1 && grep -q -F -- "$2" $folder/page }

if curl -s -o /dev/null $url/; then print -u2 "way-back: something else answers on port $port"; exit 1; fi
$containers run --rm --volume $folder:/data --entrypoint sh $before -c \
  'mkdir /data/config && cp -R /opt/orac/lib/orac-*/priv/made-up-house/home /data/config/'
right $? "a house with the files of Orac $version is there"

# What a person does on the pages, and by voice. Each file gets a text that Orac makes itself.
$containers run --rm $in_the_folder $image /opt/orac/bin/orac eval '
  {:ok, _started} = Application.ensure_all_started(:orac)
  alias Orac.{Alarms, Editor, House, Phones}
  alias Orac.Claude.Spending
  alias Orac.HomeAssistant.StandIn
  alias Orac.Phones.Signed

  # On the page Files, the button for each new file: the panel of each thing, a group and an activity for each room.
  administrator = %{administrator?: true}
  %{places: places} = Editor.all()
  things = Enum.flat_map(places, & &1.things)
  panels = for %{id: id} <- places ++ things, do: {:panel, id}
  types = for type <- Enum.uniq(for %{type: "" <> type} <- things, do: type), do: {:type_panel, type}
  names = [group: "Way Back Lamps", activity: "Way Back Evening"]
  others = for %{id: id} <- places, {kind, name} <- names, do: {kind, id, name}

  example = fn
    {kind, id, _name} -> Editor.example({kind, id})
    panel -> Editor.example(panel)
  end

  for new <- panels ++ types ++ others, text = example.(new) do
    {:ok, _file} = Editor.save(administrator, new, text, nil)
  end

  # An alarm for one day, one for each working day, and one with a day that is different.
  person = %{device: nil, room: "home/bedroom", rooms: Map.new(House.rooms(), &{&1.id, &1.name})}

  wish = %{
    do: :set, time: ~T[07:15:00], old_time: nil, day: nil, old_day: nil, each: [], from: nil, but: [], only: nil,
    minutes: nil, room: nil, either_half?: false, until: [], times: [], these: nil
  }

  for more <- [
        %{day: :tomorrow},
        %{time: ~T[06:45:00], each: [1, 2, 3, 4, 5]},
        %{time: ~T[09:30:00], each: [6, 7], but: [{{:each, 7}, ~T[10:00:00]}]}
      ] do
    {:set, _alarm, _notes} = Alarms.carry_out(Map.merge(wish, more), person)
  end

  # A phone that shows the picture of a camera. It signs with a key of its own.
  {:ok, %{code: code}} = Phones.code(administrator, "Way Back Phone")
  {public, secret} = :crypto.generate_key(:ecdh, :secp256r1)
  %{id: house} = OracWeb.ThisHouse.about()
  key = Base.encode64(public)
  {:ok, words} = Signed.trust(house, key, nil)
  signature = :crypto.sign(:ecdsa, :sha256, words, [secret, :secp256r1])
  proof = :crypto.mac(:hmac, :sha256, code, words)

  {:ok, _id} =
    Phones.trust(house, %{
      "house" => house,
      "key" => key,
      "proof" => Base.encode64(proof),
      "signature" => Base.encode64(signature)
    })

  # What Claude has cost today, and since when a blanket is on.
  Spending.add(1)
  StandIn.wall_switch("switch.bedroom_electric_blanket")
  true = Enum.any?(1..50, fn _look -> Process.sleep(100) && House.Since.all() != %{} end)
  :ok = Application.stop(:orac)' >$folder/log 2>&1
right $? 'this Orac has written what a person can want of it' || cat $folder/log
readonly own=$($containers run --rm --volume $folder:/data --entrypoint sh $image -c 'cd /data && ls *.json signing_key' | xargs)
[[ $own == 'alarms.json claude_spending.json on_since.json phones.json signing_key' ]]
right $? "its own files are there: $own"

for which in 'this Orac' "Orac $version"; do
  if [[ $which == 'this Orac' ]]; then start $image; else start $before; fi
  right $? "$which starts with them"
  files=$(log | grep -o 'Files: [0-9]*, mistakes: 0')
  if [[ $which == 'this Orac' ]]; then all=$files; fi
  [[ -n $files && $files == $all ]]
  right $? "it reads all files of the house: ${files:-$(log | grep -o 'Files: .*')}"
  shows /app/house 'Way Back Lamps' && shows /app/house 'Way Back Evening'
  right $? 'it shows the new group and the new activity'
  shows /phones 'Way Back Phone'
  right $? 'it knows the phone'
  ! log | grep -E '\[(warning|error|critical)\]'
  right $? 'its log has no warning and no error'
  # Orac gives a file that it cannot read this name.
  [[ -z $($containers exec $container find /data -name '*.old') ]]
  right $? 'it has put no file aside'
  stop
done

if (( wrong )); then
  print "way-back: $wrong wrong"
  exit 1
fi
print 'way-back: all right'

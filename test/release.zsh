#!/usr/bin/env zsh
# Starts dist/orac, which `bin/devbin build` makes, as on a computer that has only what every one has. Then it opens the
# page and each file that the page asks for. Usage: test/release.zsh [port]

setopt no_unset pipe_fail
readonly here=${0:A:h:h}
readonly port=${1:-4655}
readonly url=http://localhost:$port
readonly folder=$(mktemp -d)
integer wrong=0 orac=0

finish() {
  if (( orac )); then kill $orac; wait $orac; fi 2>/dev/null
  rm -rf "$folder"
}
trap finish EXIT

if curl -s -o /dev/null "$url/"; then print -u2 "release: something else answers on port $port"; exit 1; fi

env -i PATH=/usr/bin:/bin HOME="$folder" PORT=$port "$here/dist/orac" >"$folder/log" 2>&1 &
orac=$!
for second in {1..60}; do
  curl -fsS -o "$folder/page" "$url/" 2>/dev/null && break
  kill -0 $orac 2>/dev/null || break
  sleep 1
done
if [[ ! -s $folder/page ]]; then
  print 'release: no page. Orac says:'
  cat "$folder/log"
  exit 1
fi

opens() {
  local kind
  if kind=$(curl -fsS -o "$folder/file" -w '%{content_type}' "$url$1"); then print -r -- "ok    $1  $kind"; else print -r -- "WRONG $1"; wrong+=1; fi
}

grep -q 'Made-up house' "$folder/page" && print 'ok    the page shows the made-up house' || { print 'WRONG the page does not show the made-up house'; wrong+=1; }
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

if (( wrong )); then
  print "release: $wrong wrong"
  exit 1
fi
print 'release: all right'

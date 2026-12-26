#!/usr/bin/env zsh
# Proves the wrapper of the one file, packaging/one-file, with small made-up releases in folders of its own. It needs
# Rust alone. The real release goes through `bin/devbin build`.

setopt no_unset pipe_fail
readonly here=${0:A:h:h}
readonly folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
integer wrong=0

says() {
  if [[ $1 == yes ]]; then print -r -- "ok    $2"; else print -r -- "WRONG $2"; wrong+=1; fi
}

# expect <what> <a condition of zsh, as one text>
expect() {
  if eval "$2"; then says yes "$1"; else says no "$1"; sed 's/^/        /' "$folder/out" "$folder/err"; fi
}

# make <version>: a file $folder/<version> that holds a release which says its version and its words
make() {
  mkdir -p "$folder/release/bin" "$folder/release/lib"
  print -r -- "#!/bin/sh
echo \"$1 got: \$*\"
exit 7" >"$folder/release/bin/orac"
  chmod +x "$folder/release/bin/orac"
  head -c 3000000 /dev/urandom >"$folder/release/lib/large"
  (cd "$folder/release" && tar -czf "$folder/$1.tar.gz" -- *)
  # The optimisation of the whole program takes most of the time of a build. The real file gets it, from `bin/devbin build`.
  ORAC_RELEASE=$folder/$1.tar.gz ORAC_NAME=orac-$1 cargo build --quiet --release --locked --config 'profile.release.lto="off"' \
    --manifest-path "$here/packaging/one-file/Cargo.toml" --target-dir "$folder/target" || exit 1
  cp "$folder/target/release/orac" "$folder/$1"
}

# run <version> <word ...>: runs it with the folder orac in $cache, and keeps what it says and its status
run() {
  local version=$1
  shift
  ORAC_CACHE=$cache "$folder/$version" "$@" >"$folder/out" 2>"$folder/err"
  exit_code=$?
}

# A tar that does something else before the real one can.
fake_tar() {
  mkdir -p "$folder/fake"
  print -r -- "#!/bin/sh
$1" >"$folder/fake/tar"
  chmod +x "$folder/fake/tar"
}

integer exit_code
for version in 1 2 3; do make $version; done

cache="$folder/a cache"
run 1
expect 'the first start unpacks the release and starts it' '[[ "$(<$folder/out)" == "1 got: start" && -s $folder/err ]]'
expect 'its status is the one of Orac' '(( exit_code == 7 ))'
run 1 eval 'one word'
expect 'the next start is silent, and passes the words on' '[[ "$(<$folder/out)" == "1 got: eval one word" && ! -s $folder/err ]]'

# What a person has there, also with a name that looks like one of Orac.
readonly -a theirs=("$cache/"{draft-letters,orac-1,orac/draft-letters,orac/orac-draft-letters,orac/orac-notes}/file "$cache/orac/other")
mkdir -p "${theirs[@]:h}" && print mine | tee "${theirs[@]}" >/dev/null
run 2
expect 'a new version leaves the one before it, which can still run' '[[ -x $cache/orac/orac-1/bin/orac && -x $cache/orac/orac-2/bin/orac ]]'
run 3
expect 'the version after that takes the oldest one away' '[[ ! -e $cache/orac/orac-1 && -x $cache/orac/orac-2/bin/orac && -x $cache/orac/orac-3/bin/orac ]]'
expect 'what a person has there stays' 'cat "${theirs[@]}" >/dev/null 2>>$folder/err'

cache="$folder/killed"
fake_tar 'head -c 1000000 >"$4/half"; kill -9 $PPID'
PATH="$folder/fake:$PATH" run 1
expect 'a stop in the middle of the first start leaves no release' '(( exit_code == 137 )) && [[ ! -e $cache/orac/orac-1 && -n "$(print -r -- $cache/orac/*draft-*/half(N))" ]]'
run 1
expect 'the start after that works, and takes the half away' '[[ "$(<$folder/out)" == "1 got: start" && -z "$(print -r -- $cache/orac/*draft-*(N))" ]]'

cache="$folder/failed"
fake_tar 'echo "tar: the disk is full" >&2; exit 1'
PATH="$folder/fake:$PATH" run 1
expect 'when tar fails, Orac says so and does not start' '(( exit_code == 1 )) && grep -q "tar did not succeed" $folder/err && [[ ! -s $folder/out && ! -e $cache/orac/orac-1 ]]'

cache="$folder/two"
fake_tar 'sleep 1; exec /usr/bin/tar "$@"'
for n in 1 2; do PATH="$folder/fake:$PATH" ORAC_CACHE=$cache "$folder/1" "$n" >"$folder/out$n" 2>"$folder/err$n" & done
wait
cat "$folder"/out[12] >"$folder/out" && cat "$folder"/err[12] >"$folder/err"
expect 'two first starts at one time both work, and only one unpacks' '(( $(wc -l <$folder/err) == 1 )) && [[ "$(<$folder/out)" == $'"'1 got: 1\n1 got: 2'"' ]]'

# A folder that belongs to neither this user nor root. Most systems have one for a service of their own.
foreign=$(find /private/var /var /Library -maxdepth 3 -type d ! -user root ! -user "$(id -un)" -perm -005 -print 2>/dev/null | head -n 1)
[[ -n $foreign ]] || { foreign="$folder/foreign" && mkdir "$foreign" && sudo -n chown 1 "$foreign" || exit 1 }
cache="$folder/shared" && mkdir "$cache" && ln -s "$foreign" "$cache/orac"
run 1
expect 'in a folder of another user, it starts nothing and says why' '(( exit_code == 1 )) && [[ ! -s $folder/out ]] && grep -q "belongs to another user" $folder/err'

env -i PATH=/usr/bin:/bin "$folder/1" >"$folder/out" 2>"$folder/err"
expect 'with no folder to unpack into, it says what to set' 'grep -q "set HOME, or name a folder with ORAC_CACHE" $folder/err'
env -i PATH=/usr/bin:/bin HOME="$folder/home" "$folder/1" >"$folder/out" 2>"$folder/err"
expect 'with a home folder alone, it finds a place there' '[[ "$(<$folder/out)" == "1 got: start" && -n "$(print -r -- $folder/home/*/**/orac-1(DN))" ]]'

if (( wrong )); then
  print "one-file: $wrong wrong"
  exit 1
fi
print 'one-file: all right'

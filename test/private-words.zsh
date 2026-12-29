#!/usr/bin/env zsh
# Proves bin/private-words and its three hooks, with made-up words, in repos of its own that it deletes at the end.

setopt no_unset pipe_fail
readonly here=${0:A:h:h}
readonly folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
integer wrong=0

# No setting of the person who runs this may change what it proves.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Ada GIT_AUTHOR_EMAIL=ada@example.org GIT_COMMITTER_NAME=Ada GIT_COMMITTER_EMAIL=ada@example.org

says() {
  if [[ $1 == yes ]]; then print -r -- "ok    $2"; else print -r -- "WRONG $2"; wrong+=1; fi
}

# passes <what> <command ...>, and refused <what> <the words it must print> <command ...>
passes() {
  local what=$1 answer=yes
  shift
  "$@" >"$folder/out" 2>&1 || answer=no
  says $answer "$what"
  [[ $answer == yes ]] || sed 's/^/        /' "$folder/out"
}

refused() {
  local what=$1 words=$2 answer=no
  shift 2
  if ! "$@" >"$folder/out" 2>&1 && grep -q -F -- "$words" "$folder/out"; then answer=yes; fi
  says $answer "$what"
  [[ $answer == yes ]] || sed 's/^/        /' "$folder/out"
}

write() {
  mkdir -p "${1:h}"
  print -r -- "$2" >"$1"
  git add -A
}

cat >"$folder/words" <<'WORDS'
# Rooms of a made-up house
zanzibar[ _]room
(^|[^a-z])qx([^a-z]|$)
key-[a-z]+-[a-z0-9]
allow: key-ada-made-up
WORDS
cat >"$folder/work" <<'WORDS'
# The words of the work on it
steel giraffe
(^|[^a-z0-9])td[0-9a-f]{8}
WORDS

git init -q --bare "$folder/far"
git init -q -b main "$folder/near"
# All that follows changes the settings of a repo, commits and pushes. So it goes on only in the made-up one, eg not when the disk is full and there is none.
cd "$folder/near" && git remote add origin "$folder/far" || exit 1
mkdir bin .githooks
cp "$here/bin/private-words" bin/
cp "$here"/.githooks/* .githooks/
git config core.hooksPath .githooks
git add -A

refused 'with nothing behind it, it says how to use it' 'private-words staged' bin/private-words
refused 'with no list, a commit is refused' 'no list of words is set' git commit -q -m 'Start'
git config orac.privateWords "$folder/words"
passes 'a clean first commit passes' git commit -q -m 'Start'
passes 'a clean push passes' git push -q origin main

write a.txt 'one line
the Zanzibar Room'
refused 'a word in a file is refused, with its line' 'a.txt:2:Zanzibar Room' git commit -q -m 'Add a file'
write a.txt 'the key is key-ada-made-up'
passes 'a text that the list allows may stay' git commit -q -m 'Add a file'
write a.txt 'the key is key-ada-0123'
refused 'the same shape with another text is refused' 'a.txt:1:key-ada-0' git commit -q -m 'Change a file'
write a.txt 'clean'
refused 'a word in the message is refused' 'the message:1:zanzibar_room' git commit -q -m 'Change zanzibar_room'
passes 'the same files with a clean message pass' git commit -q -m 'Change a file'

write 'lib/zanzibar_room.txt' 'clean'
refused 'a word in the name of a file is refused' 'lib/zanzibar_room.txt' git commit -q -m 'Add a file'
git rm -q -f --cached lib/zanzibar_room.txt && rm lib/zanzibar_room.txt

printf 'PNG\0\1\2 made in the zanzibar room \0' >picture.png
git add -A
refused 'a word in a picture is refused' 'picture.png' git commit -q -m 'Add a picture'
printf 'PNG\0\1 qx \0' >picture.png
git add -A
passes 'a short word in a picture is chance, and it passes' git commit -q -m 'Add a picture'
write b.txt 'by QX'
refused 'a short word in a text is refused' 'b.txt:1' git commit -q -m 'Add a file'
git commit -q --no-verify -m 'Add a file past the check'
write b.txt 'clean'
passes 'the next commit takes the word out' git commit -q -m 'Take a word out'
refused 'a push is refused when an older commit in it has a word' 'b.txt:1' git push -q origin main
says "$([[ $(git -C "$folder/far" rev-list --count main) == 1 ]] && print yes || print no)" 'and nothing of it is in the other repo'
refused 'the check of everything finds it too' 'b.txt:1' bin/private-words all

git checkout -q -b clean origin/main
passes 'a clean branch passes' git push -q origin clean

readonly of_the_work='The Steel Giraffe has the id TD0123abcd'
write intent/notes/TD0123abcd.md "$of_the_work"
passes 'with no list for them, the words of the work pass' git commit -q -m 'Add a note'
git config orac.workWords "$folder/work"
for file in intent/notes/TD0123abcd.md .intent_critic.yml .prettierignore .gitignore; do
  write $file "$of_the_work, as before"
  passes "the words of the work may stand in $file" git commit -q -m 'Change a note'
  write $file 'the Zanzibar Room'
  refused 'and a word of the house may not' "$file:1:Zanzibar Room" git commit -q -m 'Change a note'
  git checkout -q HEAD -- $file
done
for file in a.txt usage-rules.md docs/intent/a.md intent.md; do
  write $file "$of_the_work"
  refused "the words of the work are refused in $file" "$file:1:Steel Giraffe" git commit -q -m 'Add a file'
  git rm -q -f --cached $file && rm $file
done
write docs/TD0123abcd.md 'clean'
refused 'and in the name of another file' 'the name of the file docs/TD0123abcd.md' git commit -q -m 'Add a file'
git rm -q -f --cached docs/TD0123abcd.md && rm docs/TD0123abcd.md
refused 'and in a message' 'the message:1:steel giraffe' git commit -q --allow-empty -m 'Start the steel giraffe'
passes 'a push of these notes passes' git push -q origin clean
git config orac.workWords "$folder/no-such-list"
refused 'a list that is gone stops the check' 'cannot read the list' git commit -q --allow-empty -m 'Start'
git config orac.workWords "$folder/work"

git tag -a v1 -m 'The Zanzibar Room release'
refused 'a word in the message of a tag is refused' 'the tag' git push -q origin v1
refused 'a word in the name of a branch is refused' 'the name of the branch' git push -q origin clean:qx
passes 'taking a branch away passes' git push -q origin :clean

((wrong == 0)) || { print -r -- "$wrong wrong"; exit 1 }
print 'private-words: all right'

#!/usr/bin/env zsh
# Proves packaging/testflight.zsh, in a copy of this repo that it deletes at the end. A small program stands in for Xcode:
# it writes down what it was asked, and makes an app from that. So nothing here signs, and nothing goes to Apple. It needs a
# Mac, because it reads the app with plutil.

setopt no_unset pipe_fail
readonly here=${0:A:h:h}
readonly folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
integer wrong=0

# No setting of the person who runs this may change what it proves. The archives go into a home that is not theirs.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 HOME=$folder/home
export GIT_AUTHOR_NAME=Ada GIT_AUTHOR_EMAIL=ada@example.org GIT_COMMITTER_NAME=Ada GIT_COMMITTER_EMAIL=ada@example.org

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
is() { if [[ $1 == $2 ]]; then says yes $3; else says no "$3: it is '$1'"; fi }

mkdir $folder/bin $folder/xcode $folder/home
cat >$folder/bin/xcodegen <<'XCODEGEN'
#!/bin/sh
XCODEGEN
# The file `wrong` says what is wrong with the next app or with the keys inside it, that a test of the app fails, that Apple
# refuses it, or that a person locks the screen in this step.
cat >$folder/bin/xcodebuild <<'XCODE'
#!/bin/zsh
print -r -- "$*" >>$XCODE/asked
action=$1
wrong=$(cat $XCODE/wrong 2>/dev/null)
typeset -A given
while (($#)); do
  case $1 in
    *=*) given[${1%%=*}]=${1#*=} ;;
    -*Path | -exportOptionsPlist) given[$1]=$2 ;;
  esac
  shift
done
[[ $wrong != locks-$action ]] || touch $XCODE/locked
if [[ $action == test ]]; then
  # What the app itself says while its tests run
  print '2031-02-28 12:00:00.000000+0000 Orac[1:2] [Way] nobody wants to read this, error: Error Domain=MadeUp Code=1'
  [[ ! -e $given[-derivedDataPath]/built ]] || print again >$XCODE/again
  mkdir -p $given[-derivedDataPath]
  touch $given[-derivedDataPath]/built
  [[ $wrong != red ]] || exit 65
elif [[ $action == archive && $wrong == platform ]]; then
  # Its advice begins with a tab, and has an empty line in it.
  print 'xcodebuild: error: Unable to find a destination matching the provided destination specifier:'
  print '\t\t{ generic:1, platform:iOS }\n\n\tIneligible destinations for the "Orac" scheme:\n\t\t{ platform:iOS, error:iOS 27.2 is not installed. }\n'
  print 'much that nobody wants to read'
  exit 70
elif [[ $action == archive ]]; then
  app=$given[-archivePath]/Products/Applications/Orac.app
  id=com.example.orac
  [[ $wrong != tests ]] || id+=.test
  # make <folder> <id> <what is wrong>
  make() {
    local number=$given[CURRENT_PROJECT_VERSION]
    [[ $3 != number ]] || number=1.0
    mkdir -p $1
    plutil -create xml1 $1/Info.plist
    plutil -insert CFBundleIdentifier -string $2 $1/Info.plist
    plutil -insert CFBundleShortVersionString -string $given[MARKETING_VERSION] $1/Info.plist
    plutil -insert CFBundleVersion -string $number $1/Info.plist
    [[ $3 == privacy ]] || touch $1/PrivacyInfo.xcprivacy
    print -n '\0program\0' >$1/$1:t:r
    [[ $3 != folder ]] || print -n "$HOME/orac/Shared/House.swift\0" >>$1/$1:t:r
    if [[ ${given[CODE_SIGNING_ALLOWED]:-} == NO ]]; then return; fi
    [[ $3 == shared ]] || print "<string>group.$id</string>" >$1/rights
    local team=$given[DEVELOPMENT_TEAM]
    [[ $3 != team ]] || team="not set"
    print "TeamIdentifier=$team" >$1/signer
  }
  make $app $id $wrong
  [[ $wrong == encryption ]] || plutil -insert ITSAppUsesNonExemptEncryption -bool NO $app/Info.plist
  [[ $wrong == keys ]] || make $app/PlugIns/Keys.appex $id.keys ${wrong#keys-}
elif [[ $wrong == refused ]]; then
  print 'much that nobody wants to read'
  for _ in 1 2; do
    print 'error: exportArchive The bundle version must be higher than the previously uploaded version.'
    print '  Give this build a higher number.'
    print
  done
  exit 70
else
  cp $given[-exportOptionsPlist] $XCODE/options
  [[ $(plutil -extract destination raw -o - $XCODE/options 2>/dev/null) == upload ]] || touch $given[-exportPath]/Orac.ipa
fi
XCODE
# What Xcode wrote down about the tests of the app.
cat >$folder/bin/xcrun <<'XCRUN'
#!/bin/zsh
red='{"testIdentifierString": "WayTests/testTheWay()", "failureText": "the list is empty"}'
[[ $(cat $XCODE/wrong 2>/dev/null) == red ]] || red=
print -r -- "{\"passedTests\": $RIGHT, \"testFailures\": [$red]}"
XCRUN
# A person has locked the screen when there is a file `locked`.
cat >$folder/bin/ioreg <<'IOREG'
#!/bin/zsh
state=false
[[ ! -e $XCODE/locked ]] || state=true
print "<plist version=\"1.0\"><dict><key>IOConsoleLocked</key><$state/></dict></plist>"
IOREG
cat >$folder/bin/caffeinate <<'CAFFEINATE'
#!/bin/zsh
print -r -- "$*" >$XCODE/awake
CAFFEINATE
# It says who signed where the errors go.
cat >$folder/bin/codesign <<'CODESIGN'
#!/bin/zsh
if [[ $1 == -dv ]]; then cat $argv[-1]/signer >&2; else cat $argv[-1]/rights; fi
CODESIGN
chmod +x $folder/bin/*
export XCODE=$folder/xcode RIGHT=7 PATH=$folder/bin:$PATH

git clone --quiet --bare $here $folder/origin
git -c advice.detachedHead=false clone --quiet $folder/origin $folder/repo
# All that follows deletes, commits and pushes. So it goes on only in the copy, eg not when the disk is full and there is none.
cd $folder/repo && [[ $(git remote get-url origin) == $folder/origin ]] || exit 1
# The copy that this runs in can stand on no branch at all.
git checkout --quiet -B main
# What is not in a commit yet is a part of the test too.
git -C $here diff --binary HEAD | git apply --index --allow-empty
(cd $here && git ls-files -o --exclude-standard -z | tar --null -T - -cf -) | tar -xf -
git add -A
git commit --quiet --allow-empty -m "What is here"
git push --quiet --force origin main

readonly send=packaging/testflight.zsh
readonly version=$(sed -nE 's/^ +version: "([^"]+)",$/\1/p' mix.exs)
asked() { cat $XCODE/asked 2>/dev/null }
forget() { rm -f $XCODE/*(N) }
option() { plutil -extract $1 raw -o - $XCODE/options 2>/dev/null }

passes "a check needs no team" "as Apple wants it" $send check
is "$(asked | cut -d' ' -f1 | xargs)" "test archive" "it runs the tests of the app first"
is "$(grep 'are right' $folder/out)" "$RIGHT tests are right." "it says how many they were"
is "$(asked | grep '^archive' | grep -c CODE_SIGNING_ALLOWED=NO)" 1 "it signs nothing"
is "$(asked | grep -c -e -allowProvisioningUpdates -e DEVELOPMENT_TEAM)" 0 "it uses no login"
is "$(ls $folder/home)" "" "it keeps nothing outside the repo"
is "$(cat $XCODE/again 2>/dev/null)" "" "the first check builds the app from nothing"
$send check >/dev/null
is "$(cat $XCODE/again 2>/dev/null)" again "the next one goes on from there"

forget
refused "without a team, nothing goes out" "git config orac.appleTeam" $send
git config orac.appleTeam MADEUPTEAM
print more >>README.md
refused "a change that is in no commit does not go out" "in none yet" $send
git commit --quiet --all -m "One more line"
refused "a commit that GitHub does not have does not go out" "not on main" $send
is "$(asked)" "" "so Xcode did nothing"
git push --quiet origin main

forget
print red >$XCODE/wrong
refused "an app does not go out when one of its tests fails" "WayTests/testTheWay(): the list is empty" $send
is "$(asked | cut -d' ' -f1 | xargs)" test "Xcode does not even make it"
is "$(grep -c 'nobody wants to read' $folder/out)" 0 "a person sees nothing of the app's own log"

forget
touch $XCODE/locked
refused "while the screen is locked, no app goes out" "the screen of this Mac is locked" $send
is "$(asked)" "" "so Xcode does not lose its login"
passes "a check goes on, because it needs no login" "as Apple wants it" $send check
for step in test archive; do
  forget
  print locks-$step >$XCODE/wrong
  refused "when it locks in the step $step, no app goes out" "the screen of this Mac is locked" $send
  is "$(asked | tail -n 1 | cut -d' ' -f1)" $step "Xcode does nothing after that step"
done

forget
print platform >$XCODE/wrong
refused "when Xcode has nothing to build for a phone, a person sees what is missing" "iOS 27.2 is not installed" $send
is "$(grep -c 'nobody wants to read' $folder/out)" 0 "and nothing else either"

for wrong_app in \
  "tests:this is the app for tests" \
  "encryption:needs no licence" \
  "number:Orac.app does not say that it is $version" \
  "privacy:Orac.app has no PrivacyInfo.xcprivacy" \
  "folder:Orac.app names a folder of this computer" \
  "team:the signature of Orac.app is not from the team" \
  "shared:the signature of Orac.app does not name group.com.example.orac" \
  "keys:Keys.appex does not say that it is $version" \
  "keys-number:Keys.appex does not say that it is $version" \
  "keys-privacy:Keys.appex has no PrivacyInfo.xcprivacy" \
  "keys-folder:Keys.appex names a folder of this computer" \
  "keys-team:the signature of Keys.appex is not from the team" \
  "keys-shared:the signature of Keys.appex does not name group.com.example.orac"; do
  forget
  print ${wrong_app%%:*} >$XCODE/wrong
  refused "an app does not go out with a wrong ${wrong_app%%:*}" "${wrong_app#*:}" $send
  is "$(asked | grep -c -e -exportArchive)" 0 "Apple hears nothing of it"
done

forget
passes "a good app goes to Apple" "Apple has the app of Orac $version, build $(git rev-list --count HEAD)" $send
is "$(cat $XCODE/again 2>/dev/null)" "" "it is built from nothing"
is "$(asked | grep -o 'DEVELOPMENT_TEAM=[^ ]*')" DEVELOPMENT_TEAM=MADEUPTEAM "the team signs"
is "$(option method) $(option destination) $(option teamID)" "app-store-connect upload MADEUPTEAM" "it goes to TestFlight, from that team"
is "$(option manageAppVersionAndBuildNumber)" false "it keeps its number"
is "$(option testFlightInternalTestingOnly)" "" "a person can give it to testers outside the team too"
is "$(ls $folder/home/Library/Developer/Xcode/Archives/*)" "Orac $version ($(git rev-list --count HEAD)).xcarchive" "Xcode finds the archive later"
is "$(cut -d' ' -f1,2 $XCODE/awake 2>/dev/null)" "-d -w" "the screen does not lock itself before the end"
is "$(git status --porcelain)" "" "the repo stays as it is"
readonly before=$(git rev-list --count HEAD)
git commit --quiet --allow-empty -m "One more"
git push --quiet origin main
forget
rm -rf dist
passes "the next commit is the next build, also where nothing is built yet" "build $((before + 1))" $send

forget
print refused >$XCODE/wrong
refused "when Apple refuses it, a person sees why" "must be higher than the previously uploaded version" $send
is "$(grep -c 'Give this build a higher number' $folder/out)" 1 "and what to do about it, once"
is "$(grep -c 'nobody wants to read' $folder/out)" 0 "and nothing else"

forget
passes "the registered devices get a file" "dist/apple/Orac.ipa runs on each registered device" $send devices
is "$(option method) $(option destination)" "release-testing " "it does not go to TestFlight"
is "$(ls dist/apple/Orac.ipa)" dist/apple/Orac.ipa "the file is there"

if ((wrong > 0)); then
  print "testflight: $wrong wrong"
  exit 1
fi
print "testflight: all right"

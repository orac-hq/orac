#!/usr/bin/env zsh
# Proves packaging/mac-app.zsh, on a small made-up Orac that it deletes at the end. A small program stands in for Xcode, and
# makes an app from `echo`. The signatures are real ones, for this Mac alone, so this needs a Mac.

setopt no_unset pipe_fail
readonly make=${0:A:h:h}/packaging/mac-app.zsh
readonly folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
integer wrong=0

# No setting of the person who runs this may change what it proves, and nothing goes into their home.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 HOME=$folder/home
export GIT_AUTHOR_NAME=Ada GIT_AUTHOR_EMAIL=ada@example.org GIT_COMMITTER_NAME=Ada GIT_COMMITTER_EMAIL=ada@example.org

says() {
  if [[ $1 == yes ]]; then print -r -- "ok    $2"; else print -r -- "WRONG $2"; wrong+=1; fi
}
is() { if [[ $1 == $2 ]]; then says yes $3; else says no "$3: it is '$1'"; fi }
# passes <what> <the words it must print>, and refused, which must also fail
passes() {
  local answer=no
  if $make $repo >$folder/out 2>&1 && grep -q -F -- "$2" $folder/out; then answer=yes; fi
  says $answer $1
  [[ $answer == yes ]] || sed 's/^/        /' $folder/out
}
refused() {
  local answer=no
  if ! $make $repo >$folder/out 2>&1 && grep -q -F -- "$2" $folder/out; then answer=yes; fi
  says $answer $1
  [[ $answer == yes ]] || sed 's/^/        /' $folder/out
}

mkdir $folder/{bin,home,xcode}
cat >$folder/bin/xcodegen <<'XCODEGEN'
#!/bin/sh
XCODEGEN
# The file `wrong` says what is wrong with the next app, or that Xcode stops.
cat >$folder/bin/xcodebuild <<'XCODE'
#!/bin/zsh
print -r -- "$*" >$XCODE/asked
wrong=$(cat $XCODE/wrong 2>/dev/null)
[[ $wrong != stops ]] || { print -u2 'Way.swift:1:1: error: the house is not there'; exit 65 }
typeset -A given
while (($#)); do
  case $1 in
    *=*) given[${1%%=*}]=${1#*=} ;;
    -archivePath) given[$1]=$2 ;;
  esac
  shift
done
app=$given[-archivePath]/Products/Applications/Orac.app
mkdir -p $app/Contents/{MacOS,Resources} $given[-archivePath]/dSYMs/Orac.app.dSYM
cp /bin/echo $app/Contents/MacOS/Orac
[[ $wrong == privacy ]] || touch $app/Contents/Resources/PrivacyInfo.xcprivacy
[[ $wrong != folder ]] || print -n "$HOME/orac/Shared/House.swift\0" >$app/Contents/Resources/Metadata
id=com.example.orac
[[ $wrong != tests ]] || id+=.test
[[ $wrong != number ]] || given[CURRENT_PROJECT_VERSION]=1.0
list=$app/Contents/Info.plist
plutil -create xml1 $list
plutil -insert CFBundleExecutable -string Orac $list
plutil -insert CFBundleIdentifier -string $id $list
plutil -insert CFBundleShortVersionString -string $given[MARKETING_VERSION] $list
plutil -insert CFBundleVersion -string $given[CURRENT_PROJECT_VERSION] $list
cp $RIGHTS $XCODE/rights
[[ $wrong != rights ]] || plutil -insert 'com\.apple\.security\.device\.camera' -bool YES $XCODE/rights
codesign --force --sign - --entitlements $XCODE/rights $app 2>/dev/null
XCODE
chmod +x $folder/bin/*
export XCODE=$folder/xcode RIGHTS=$make:h/mac-app.entitlements PATH=$folder/bin:$PATH

readonly repo=$folder/repo
readonly app=$repo/dist/mac/Orac.app
mkdir -p $repo/native/apple/Orac/App $repo/priv/static/fonts
cd $repo
print '      version: "1.2.3",' >mix.exs
print dist/ >.gitignore
print 'name: Orac' >native/apple/Orac/project.yml
git init --quiet
git add -A
git commit --quiet -m "A small Orac"
git commit --quiet --allow-empty -m "One more"

value() { plutil -extract $1 raw -o - $app/Contents/Info.plist 2>/dev/null }
listed() { plutil -convert json -r -o - - }

passes "it makes the app" "dist/mac/Orac.app is Orac 1.2.3 for the Mac, build 2."
is "$(value OracCommit)" "$(git rev-parse HEAD)" "the app names its commit"
is "$(codesign --verify --strict $app 2>&1)" "" "its signature is whole"
is "$(codesign -d --entitlements - --xml $app 2>/dev/null | listed)" "$(listed <$RIGHTS)" "it has the rights in the file"
is "$(codesign -dv $app 2>&1 | grep -c 'flags=.*runtime')" 1 "and the hardened runtime, as Apple wants it"
is "$(ls dist/mac)" Orac.app "no second app stays"
is "$(ls $HOME/Library/Developer/Xcode/Archives/*/*)" Orac.app.dSYM "what reads the report of a crash stays"
is "$(grep -c -e -allowProvisioningUpdates -e DEVELOPMENT_TEAM $XCODE/asked)" 0 "it uses no login"
is "$(git status --porcelain)" "" "the repo stays as it is"

print more >>README.md
passes "a change that is not in the app changes nothing" "is Orac 1.2.3"
is "$(value OracCommit)" "$(git rev-parse HEAD)" "the app still names its commit"
print more >>native/apple/Orac/App/Way.swift
passes "a change of the app does not stop it" "is Orac 1.2.3"
is "$(value OracCommit)" "" "but then the app names no commit"

print stops >$XCODE/wrong
refused "when Xcode stops, a person sees why" "error: the house is not there"
is "$(ls dist/mac)" "" "and no older app stays"
for wrong_app in \
  "tests:this is the app for tests" \
  "number:the app does not say that it is 1.2.3, build 2" \
  "privacy:the app has no PrivacyInfo.xcprivacy" \
  "folder:the app names a folder of this computer" \
  "rights:mac-app.entitlements does not have the rights"; do
  print ${wrong_app%%:*} >$XCODE/wrong
  refused "no app goes out with a wrong ${wrong_app%%:*}" "${wrong_app#*:}"
done
is "$(grep -c camera $folder/out)" 1 "and a person sees which right it is"

if ((wrong > 0)); then
  print "mac-app: $wrong wrong"
  exit 1
fi
print "mac-app: all right"

#!/usr/bin/env zsh
# Makes the app for the Mac, and looks at it. `bin/devbin release` runs this. Then it signs dist/mac/Orac.app with the
# Developer ID of the maker, and has Apple check it, as bin/.devbin/config.yaml says.
#
#   packaging/mac-app.zsh             make it from the code here
#   packaging/mac-app.zsh <folder>    make it from the code in that folder, eg of an older version of Orac
#
# The app has the version of Orac. The number of commits is the number of the build, and `OracCommit` in its Info.plist is the
# commit. The app has a signature for this Mac alone, so this needs no team and no login.

setopt err_exit no_unset pipe_fail
readonly me=${0:A}
readonly rights=$me:h/mac-app.entitlements

fail() {
  print -ru2 -- "mac-app: $1"
  exit 1
}

usage() {
  sed -n '2,/^$/s/^# \{0,1\}//p' $me
}

case "$#:${1:-}" in
  0:) cd $me:h:h ;;
  1:-h | 1:--help) usage; exit ;;
  1:?*) cd $1 ;;
  *) usage >&2; exit 2 ;;
esac
[[ -n $(whence xcodegen) ]] || fail 'XcodeGen is not here. Get it with: brew install xcodegen'
xcodegen generate --quiet --spec native/apple/Orac/project.yml

readonly out=dist/mac
readonly archive=$out/Orac.xcarchive
readonly app=$out/Orac.app
version=$(sed -nE 's/^ +version: "([^"]+)",$/\1/p' mix.exs)
number=$(git rev-list --count HEAD)
readonly version number

rm -rf $out
mkdir -p $out
print "Xcode makes the app of Orac $version for the Mac, build $number."
# Only for a Mac with Apple silicon, because nobody has tried the app on another one.
xcodebuild archive -quiet -project native/apple/Orac/Orac.xcodeproj -scheme Orac -configuration Release \
  -destination generic/platform=macOS -derivedDataPath $out/build -archivePath $archive \
  MARKETING_VERSION=$version CURRENT_PROJECT_VERSION=$number ARCHS=arm64
mv $archive/Products/Applications/Orac.app $app

# What packaging/testflight.zsh asks of the app for a phone. A Mac has the files of an app in other places.
value() {
  plutil -extract $1 raw -o - $app/Contents/Info.plist 2>/dev/null || true
}
[[ $(value CFBundleIdentifier) != *.test ]] || fail 'this is the app for tests'
[[ "$(value CFBundleShortVersionString) $(value CFBundleVersion)" == "$version $number" ]] ||
  fail "the app does not say that it is $version, build $number"
[[ -f $app/Contents/Resources/PrivacyInfo.xcprivacy ]] || fail 'the app has no PrivacyInfo.xcprivacy'
# A folder at home has the name of a person in it, and that goes to nobody.
if grep -r -q -a -F ${HOME:h}/ $app; then fail 'the app names a folder of this computer'; fi

# The release signs the app with the rights in this file. Xcode gives it those that project.yml names, and a person tries it
# with those. With another right in one of the two places, the app of the release would not do what the person has tried.
listed() {
  plutil -convert json -r -o - -
}
diff <(listed <$rights) <(codesign -d --entitlements - --xml $app 2>/dev/null | listed) >&2 ||
  fail "$rights:t does not have the rights that project.yml gives the app"

# With a change that is in no commit, the app names none, as `bin/devbin build` does it.
if [[ -z $(git status --porcelain -- mix.exs native/apple/Orac priv/static/fonts) ]]; then
  plutil -insert OracCommit -string $(git rev-parse HEAD) $app/Contents/Info.plist
fi
codesign --force --sign - --options runtime --entitlements $rights $app

# Without this file, nobody can read the report of a crash. No second app stays, because macOS could open that one in place of
# the one that a person has.
readonly kept="$HOME/Library/Developer/Xcode/Archives/$(date +%F)/Orac $version ($number) for the Mac"
mkdir -p $kept
rm -rf $kept/Orac.app.dSYM
mv $archive/dSYMs/Orac.app.dSYM $kept/
rm -rf $archive $out/build
print "$app is Orac $version for the Mac, build $number."

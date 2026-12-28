#!/usr/bin/env zsh
# Runs the tests of the app, builds it for the iPhone and the iPad from this commit, looks at it, and sends it to TestFlight.
#
#   packaging/testflight.zsh           test it, build it, look at it, and send it to TestFlight
#   packaging/testflight.zsh devices   make dist/apple/Orac.ipa for the registered devices of the team, with no TestFlight
#   packaging/testflight.zsh check     test it, build it and look at it, and no more. This needs no team and no login
#
# The app has the version of Orac, and the number of commits is the number of the build. So a build changes nothing in this
# repo. The team at Apple is in no file here either: git config orac.appleTeam <its ten letters and digits>. Xcode signs with
# the login in its settings, so there is no key and no certificate to keep.

setopt err_exit no_unset pipe_fail
readonly me=${0:A}
cd $me:h:h

fail() {
  print -ru2 -- "testflight: $1"
  exit 1
}

usage() {
  sed -n '2,/^$/s/^# \{0,1\}//p' $me
}

# Xcode cannot read its login while the screen is locked. It takes that for a broken login, and forgets the account.
login_open() {
  [[ $(ioreg -n Root -d1 -a | plutil -extract IOConsoleLocked raw -o - -) == false ]] ||
    fail 'the screen of this Mac is locked, and Xcode would forget its login then. Unlock the screen, and start again'
}

case "$#:${1:-}" in
  0:) readonly what=send ;;
  1:devices | 1:check) readonly what=$1 ;;
  1:-h | 1:--help) usage; exit ;;
  *) usage >&2; exit 2 ;;
esac
[[ -n $(whence xcodegen) ]] || fail 'XcodeGen is not here. Get it with: brew install xcodegen'

readonly out=dist/apple
readonly archive=$out/Orac.xcarchive
readonly app=$archive/Products/Applications/Orac.app
# The keys for the Lock Screen are a program of their own, inside the app.
readonly keys=$app/PlugIns/Keys.appex
readonly version=$(sed -nE 's/^ +version: "([^"]+)",$/\1/p' mix.exs)
readonly number=$(git rev-list --count HEAD)

typeset -a signature
if [[ $what == check ]]; then
  signature=(CODE_SIGNING_ALLOWED=NO)
else
  team=$(git config orac.appleTeam) || fail 'say which team signs: git config orac.appleTeam <its ten letters and digits>'
  [[ -z $(git status --porcelain) ]] || fail 'an app for a phone is made from a commit, and something here is in none yet'
  git fetch --quiet origin main
  git merge-base --is-ancestor HEAD FETCH_HEAD || fail 'this commit is not on main at GitHub yet, so nobody could find it again'
  login_open
  # The screen does not lock itself before the end. A person can still lock it.
  caffeinate -d -w $$ &
  signature=(-allowProvisioningUpdates DEVELOPMENT_TEAM=$team CODE_SIGN_STYLE=Automatic 'CODE_SIGN_IDENTITY=Apple Development')
fi

# xcode <words>: Xcode says very much, so that goes into a file. When it stops, a person sees why.
xcode() {
  local -i stopped=0
  if [[ "$*" == *-allowProvisioningUpdates* ]]; then login_open; fi
  xcodebuild "$@" >$out/step 2>&1 || stopped=1
  cat $out/step >>$out/log
  if ((stopped == 0)); then return; fi
  errors $out/step >&2
  tests '.testFailures[] | "\(.testIdentifierString): \(.failureText)"' >&2
  fail "Xcode stopped. $out/log has all that it said"
}

# errors <file>: what is wrong in the words of Xcode, each once, with the advice below it. The app says "error: " in its own
# log too, in the middle of a line.
errors() {
  LC_ALL=C awk '
    function show() { if (text != "" && !shown[text]++) printf "%s", text; text = empty = "" }
    /^([^ ]+: |\/.*: )?(fatal )?error: / { show(); text = $0 "\n"; next }
    text != "" && /^[ \t]/ { text = text empty $0 "\n"; empty = ""; next }
    text != "" && $0 == "" { empty = empty "\n"; next }
    { show() }
    END { show() }
  ' $1
}

# tests <question>: the tests run in several processes, so the log has neither their number nor why one of them failed. The
# result of Xcode has both.
tests() {
  xcrun xcresulttool get test-results summary --path $out/tests.xcresult 2>>$out/log | jq -r $1 || true
}

# A check can go on from what the last one has built. What goes to a phone is built from nothing.
if [[ $what == check && -d $out ]]; then
  find $out -mindepth 1 -maxdepth 1 ! -name build -exec rm -rf {} +
else
  rm -rf $out
fi
mkdir -p $out
xcodegen generate --quiet --spec native/apple/Orac/project.yml
print 'The tests of the app run on this Mac.'
# A test that hangs ends after a minute, and the log names it.
xcode test -project native/apple/Orac/Orac.xcodeproj -scheme Orac -destination platform=macOS -derivedDataPath $out/build \
  -resultBundlePath $out/tests.xcresult -test-timeouts-enabled YES -default-test-execution-time-allowance 60
tests '"\(.passedTests) tests are right."'
print "Xcode makes the app of Orac $version, build $number."
xcode archive -project native/apple/Orac/Orac.xcodeproj -scheme Orac -configuration Release \
  -destination generic/platform=iOS -derivedDataPath $out/build -archivePath $archive \
  MARKETING_VERSION=$version CURRENT_PROJECT_VERSION=$number $signature

# With one of these, Apple refuses the app some minutes after it came, or asks a question about each build.
value() {
  plutil -extract $2 raw -o - $1/Info.plist 2>/dev/null || true
}
[[ $(value $app CFBundleIdentifier) != *.test ]] || fail 'this is the app for tests'
[[ $(value $app ITSAppUsesNonExemptEncryption) == false ]] ||
  fail 'the app does not say that its encryption needs no licence'
readonly shared=group.$(value $app CFBundleIdentifier)
for part in $app $keys; do
  [[ "$(value $part CFBundleShortVersionString) $(value $part CFBundleVersion)" == "$version $number" ]] ||
    fail "$part:t does not say that it is $version, build $number"
  [[ -f $part/PrivacyInfo.xcprivacy ]] || fail "$part:t has no PrivacyInfo.xcprivacy"
  # A folder at home has the name of a person in it, and that goes to nobody.
  if grep -q -a -F ${HOME:h}/ $part/$part:t:r; then fail "$part:t names a folder of this computer"; fi
  # A check signs nothing, so it cannot look at a signature.
  if [[ $what == check ]]; then continue; fi
  # A person can be in more than one team, and an app that is signed for this Mac alone has none.
  [[ $(codesign -dv $part 2>&1) == *"TeamIdentifier=$team"* ]] ||
    fail "the signature of $part:t is not from the team in git config orac.appleTeam"
  # Without the folder that both share, the keys know no house, and nothing says so.
  [[ $(codesign -d --entitlements - --xml $part 2>/dev/null) == *"<string>$shared</string>"* ]] ||
    fail "the signature of $part:t does not name $shared"
done

if [[ $what == check ]]; then
  print "The app is as Apple wants it: $app"
  exit
fi

# option <name> <type> <value>: how the app leaves this computer
option() {
  plutil -insert $1 -$2 $3 $out/options.plist
}
plutil -create xml1 $out/options.plist
option teamID string $team
option signingStyle string automatic
if [[ $what == devices ]]; then
  option method string release-testing
else
  option method string app-store-connect
  option destination string upload
  # Else Xcode gives the build another number.
  option manageAppVersionAndBuildNumber bool NO
fi
xcode -exportArchive -allowProvisioningUpdates -archivePath $archive -exportOptionsPlist $out/options.plist -exportPath $out

if [[ $what == devices ]]; then
  print "$out/Orac.ipa runs on each registered device of the team, for a year at most. Put it on one with:"
  print "  xcrun devicectl device install app --device <the name of the device> $out/Orac.ipa"
  exit
fi

# Xcode looks here for each app that went out. Without this, nobody can read the report of a crash.
readonly kept="$HOME/Library/Developer/Xcode/Archives/$(date +%F)/Orac $version ($number).xcarchive"
mkdir -p $kept:h
rm -rf $kept
mv $archive $kept
print "Apple has the app of Orac $version, build $number. In some minutes, TestFlight offers it to the team."

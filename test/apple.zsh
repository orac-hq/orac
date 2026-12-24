#!/usr/bin/env zsh
# Looks at the app for the iPhone, the iPad and the Mac: at its code, with its tests, and at the app as TestFlight would get
# it. It needs a Mac with Xcode 27 and XcodeGen, but no login and no team. Nothing here goes to Apple.
#
# GitHub does not do this, because nothing of Orac runs on a Mac there. So run it before a change of the app goes in, or a
# change of a file that the app and the pages share. native/apple/Orac/README.md names those files.

setopt err_exit no_unset pipe_fail
cd ${0:A:h:h}
readonly log=$(mktemp)
trap 'rm -f $log' EXIT

fail() {
  print -ru2 -- "apple: $1"
  exit 1
}
[[ $OSTYPE == darwin* ]] || fail 'this needs a Mac'
[[ -n $(whence xcodegen) ]] || fail 'XcodeGen is not here. Get it with: brew install xcodegen'

(
  cd native/apple/Orac
  swift format lint --strict --recursive App Tests
  xcodegen generate --quiet
)
# Xcode says very much, so a person sees only what went wrong.
if ! xcodebuild -project native/apple/Orac/Orac.xcodeproj -scheme Orac -destination platform=macOS test >$log 2>&1; then
  { grep -a -E '(^|[ :])error: ' $log || true } | sort -u >&2
  fail 'the tests of the app do not pass'
fi
grep -a -E 'Executed [0-9]+ tests' $log | tail -1

test/testflight.zsh
packaging/testflight.zsh check
print 'apple: all right'

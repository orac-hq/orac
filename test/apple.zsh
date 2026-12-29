#!/usr/bin/env zsh
# Looks at the app for the iPhone, the iPad and the Mac: at its code, with its tests, and at the app as TestFlight would get
# it. It needs a Mac with Xcode 27 and XcodeGen, but no login and no team. Nothing here goes to Apple.
#
# GitHub does not do this, because nothing of Orac runs on a Mac there. So run it before a change of the app goes in, or a
# change of a file that the app and the pages share. native/apple/Orac/README.md names those files.

setopt err_exit no_unset pipe_fail
cd ${0:A:h:h}

if [[ $OSTYPE != darwin* ]]; then
  print -u2 'apple: this needs a Mac'
  exit 1
fi
swift format lint --strict --recursive native/apple/Orac/{App,Keys,Shared,Tests}
test/testflight.zsh
test/mac-app.zsh
packaging/testflight.zsh check
print 'apple: all right'

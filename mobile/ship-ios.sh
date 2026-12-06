#!/bin/zsh
# Build the iPhone app from this checkout, install it on the Duo, then archive it and upload it to TestFlight.
# The same steps as Tapestry's ~/Developer/lumora-ship.sh. Upload only: nothing here submits for review.
#
# Usage: mobile/ship-ios.sh               build number = last + 1, kept in ~/Developer/Caseta-archives/last-build
#        mobile/ship-ios.sh --no-install  skip the Duo, just archive and upload
#
# If the upload fails with "User interaction is not allowed", the Mac was locked; with "No signing certificate
# iOS Distribution", Xcode's Apple Account sign-in has expired (Xcode > Settings > Accounts). Either way the archive
# is kept: rerun only the exportArchive line below on it, then write its number to last-build.
set -u
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
M=${0:A:h}; A=~/Developer/Caseta-archives; D=~/Developer/caseta-build; mkdir -p $A
TEAM=5J455ULRS7
UDID=00008160-00161DCC2670000A   # Collin's iPhone Duo
INSTALL=1; [ "${1:-}" = "--no-install" ] && INSTALL=0
LAST=$(cat $A/last-build 2>/dev/null || echo 0); N=$((LAST + 1))
cd $M && npx cap sync ios >/dev/null 2>&1 || { echo "CAP SYNC FAILED"; exit 1; }
COMMIT=$(git rev-parse --short HEAD)
cd $M/ios/App

# 1. device build + install on the Duo
if [ $INSTALL = 1 ]; then
  xcodebuild -project App.xcodeproj -scheme App -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath $D -allowProvisioningUpdates build -quiet 2>&1 | grep -E " error:" | head
  L=$A/install.log
  for t in 1 2 3; do
    pkill -f "devicectl device install" 2>/dev/null; killall CoreDeviceService remotepairingd 2>/dev/null; sleep 6
    xcrun devicectl device install app --device $UDID $D/Build/Products/Debug-iphoneos/App.app > $L 2>&1 &
    for i in $(seq 1 30); do sleep 5; grep -qi "installationURL\|ERROR" $L && break; done
    grep -q installationURL $L && break
  done
  if grep -q installationURL $L; then echo "INSTALLED $COMMIT"; else echo "INSTALL FAILED: $(grep -i error $L | head -1)"; fi
fi

# 2. archive + upload
AR=$A/Caseta-$N.xcarchive; rm -rf $AR
xcodebuild -project App.xcodeproj -scheme App -configuration Release -destination 'generic/platform=iOS' -archivePath $AR -allowProvisioningUpdates CURRENT_PROJECT_VERSION=$N archive -quiet 2>&1 | grep -E " error:" | head
[ -d $AR ] || { echo "ARCHIVE FAILED"; exit 1; }
cat > $A/export.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string><key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM</string><key>signingStyle</key><string>automatic</string>
<key>uploadSymbols</key><true/><key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
P
OUT=$(xcodebuild -exportArchive -archivePath $AR -exportOptionsPlist $A/export.plist -exportPath $A/export-$N -allowProvisioningUpdates 2>&1)
if echo "$OUT" | grep -q "EXPORT SUCCEEDED"; then echo $N > $A/last-build; echo "UPLOADED 1.0 ($N) from $COMMIT"; else echo "UPLOAD FAILED (archive kept at $AR)"; echo "$OUT" | grep -iE "error" | head -5; fi

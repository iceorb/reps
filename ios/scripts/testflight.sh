#!/bin/zsh
# Archives Reps with the next build number and uploads it to TestFlight.
# Needs ~/.appstoreconnect/reps.env with ASC_KEY_ID and ASC_ISSUER_ID, and the matching AuthKey_<id>.p8.
set -euo pipefail
cd "$(dirname "$0")/.."

source "$HOME/.appstoreconnect/reps.env"
: "${ASC_KEY_ID:?set ASC_KEY_ID in ~/.appstoreconnect/reps.env}"
: "${ASC_ISSUER_ID:?set ASC_ISSUER_ID in ~/.appstoreconnect/reps.env}"
KEY="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"
[[ -f "$KEY" ]] || KEY="$HOME/Downloads/AuthKey_$ASC_KEY_ID.p8"
[[ -f "$KEY" ]] || { echo "No AuthKey_$ASC_KEY_ID.p8 found"; exit 1; }
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

CURRENT=$(grep -m1 -oE 'CURRENT_PROJECT_VERSION = [0-9]+' Reps.xcodeproj/project.pbxproj | grep -oE '[0-9]+')
BUILD=$((CURRENT + 1))
sed -i '' -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $BUILD;/" Reps.xcodeproj/project.pbxproj
VERSION=$(grep -m1 -oE 'MARKETING_VERSION = [0-9.]+' Reps.xcodeproj/project.pbxproj | grep -oE '[0-9.]+$')

WORK="${TMPDIR:-/tmp}/reps-testflight"
ARCHIVE="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/Reps $VERSION ($BUILD).xcarchive"
mkdir -p "$WORK" "$(dirname "$ARCHIVE")"
cat > "$WORK/UploadOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>destination</key><string>upload</string>
	<key>signingStyle</key><string>automatic</string>
	<key>teamID</key><string>AA6N5RQRZ7</string>
</dict>
</plist>
PLIST

echo "Archiving Reps $VERSION ($BUILD)"
xcodebuild -project Reps.xcodeproj -scheme Reps -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$WORK/dd" -archivePath "$ARCHIVE" "${AUTH[@]}" archive > "$WORK/archive.log" 2>&1 \
  || { grep -E 'error:' "$WORK/archive.log" | head -20; exit 1; }

echo "Uploading"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$WORK/UploadOptions.plist" \
  -exportPath "$WORK/export" "${AUTH[@]}" > "$WORK/upload.log" 2>&1 \
  || { grep -iE 'error' "$WORK/upload.log" | head -20; exit 1; }
echo "Uploaded Reps $VERSION ($BUILD)"

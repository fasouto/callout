#!/bin/sh
# Builds a notarized, stapled Callout-<version>.dmg in build/release/, and the
# appcast.xml that tells installed copies about it.
#
#     CALLOUT_RELEASE_NOTES=notes.md scripts/release.sh
#     scripts/release.sh --no-appcast
#
# Needs a "Developer ID Application" certificate in your keychain, a notarytool
# keychain profile (CALLOUT_NOTARY_PROFILE, default callout-notary) and the
# Sparkle key that signs updates. It checks all three before building. Never
# installs, launches or publishes anything.
#
# The notes file is Markdown. The update window shows it, and the GitHub
# release can use it too. --no-appcast skips the Sparkle key and the appcast,
# for a test build before the key exists.
#
# The app is notarized and stapled first, then the DMG that holds it, so the
# app still opens offline after it is dragged out of the DMG.
set -e

appcast=yes
case ${1:-} in
  --no-appcast) appcast=no ;;
  "") ;;
  *) echo "Usage: CALLOUT_RELEASE_NOTES=<notes.md> scripts/release.sh [--no-appcast]" >&2; exit 1 ;;
esac
# A relative path is relative to where the script was started.
case ${CALLOUT_RELEASE_NOTES:-} in
  "" | /*) notes=${CALLOUT_RELEASE_NOTES:-} ;;
  *) notes=$PWD/$CALLOUT_RELEASE_NOTES ;;
esac

cd "$(dirname "$0")/.."

profile=${CALLOUT_NOTARY_PROFILE:-callout-notary}
cert_kind="Developer ID Application"
. scripts/signing.sh

if [ "$identity" = - ]; then
  cat >&2 <<EOF
No "$cert_kind" certificate in your keychain.
Create it in Xcode: Settings, Accounts, select the paid team (not "Personal
Team"), Manage Certificates, +, Developer ID Application.
EOF
  exit 1
fi

if ! xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1; then
  cat >&2 <<EOF
No working notarytool keychain profile named "$profile".
Create an app-specific password at account.apple.com, then run in Terminal:
  xcrun notarytool store-credentials $profile --apple-id <Apple ID> --team-id <Team ID>
To use another profile name, set CALLOUT_NOTARY_PROFILE.
EOF
  exit 1
fi

command -v xcodegen >/dev/null || { echo "xcodegen is missing. Install it with: brew install xcodegen" >&2; exit 1; }

scripts/make-acknowledgements.sh --check

# make-acknowledgements.sh has resolved the packages, Sparkle's tools included.
sparkle_bin=Packages/CalloutKit/.build/artifacts/sparkle/Sparkle/bin
if [ "$appcast" = yes ]; then
  [ -f "$notes" ] || {
    echo "Set CALLOUT_RELEASE_NOTES to a Markdown file with this version's release notes." >&2
    exit 1
  }
  if ! key=$("$sparkle_bin/generate_keys" -p 2>/dev/null); then
    cat >&2 <<EOF
No Sparkle key in your Keychain. Installed copies of Callout only accept an
update signed with it. Create it once with:
  $sparkle_bin/generate_keys
Put the public key it prints in project.yml, as SUPublicEDKey, and commit it.
Then back up the private key. Export it to a file, keep that file somewhere
safe such as your password manager, and delete it here:
  $sparkle_bin/generate_keys -x sparkle-private-key.txt
If the key is lost, copies already installed can never update again.
For a test build without the appcast, run scripts/release.sh --no-appcast.
EOF
    exit 1
  fi
  grep -qF "SUPublicEDKey: $key" project.yml || {
    echo "SUPublicEDKey in project.yml is not the public key of the Sparkle key in your Keychain, $key" >&2
    exit 1
  }
fi

# Submits a file, waits, and on anything but Accepted prints Apple's log.
notarize() {
  result=$(mktemp)
  xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json >"$result" || true
  id=$(plutil -extract id raw -o - "$result" 2>/dev/null || true)
  status=$(plutil -extract status raw -o - "$result" 2>/dev/null || true)
  rm -f "$result"
  if [ "$status" != Accepted ]; then
    echo "Notarization of $1 ended as: ${status:-no answer from Apple}" >&2
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$profile" >&2
    exit 1
  fi
}

app="$PWD/build/ReleaseDerivedData/Build/Products/Release/Callout.app"
# A failed build must not leave the previous one behind to be shipped.
rm -rf "$app"

xcodegen generate >/dev/null
# The generic destination builds for Apple silicon and Intel alike.
# OTHER_CODE_SIGN_FLAGS reaches Xcode's own signing and the helper's build phase.
# Without CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO, Xcode adds get-task-allow even
# in Release, and notarization rejects it.
xcodebuild -project Callout.xcodeproj -scheme Callout -configuration Release \
  -destination generic/platform=macOS \
  -derivedDataPath build/ReleaseDerivedData \
  CODE_SIGN_IDENTITY="$identity" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$team" \
  OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build \
  | grep -E '^\*\* BUILD|error:' || true

[ -d "$app" ] || { echo "The build did not produce $app" >&2; exit 1; }
cmp -s App/Acknowledgements.txt "$app/Contents/Resources/Acknowledgements.txt" \
  || { echo "The app is missing App/Acknowledgements.txt, which the libraries' licences require." >&2; exit 1; }
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
[ "$("$app/Contents/Helpers/callout" --version)" = "callout $version" ] \
  || { echo "The callout tool inside the app does not say it is version $version." >&2; exit 1; }

codesign --verify --deep --strict "$app"
# Every program in the bundle, Sparkle's helpers included. The check above
# passes nested code that is signed only ad hoc, and notarization does not.
find "$app" -type f -perm +111 | while read -r part; do
  info=$(codesign -dvv "$part" 2>&1)
  echo "$info" | grep -qF "Authority=$identity" \
    || { echo "$part is not signed with $identity." >&2; exit 1; }
  echo "$info" | grep -q 'flags=0x10000(runtime)' \
    || { echo "$part is not signed with the hardened runtime." >&2; exit 1; }
  echo "$info" | grep -q '^Timestamp=' \
    || { echo "$part has no secure timestamp." >&2; exit 1; }
  ! codesign -d --entitlements - "$part" 2>/dev/null | grep -q get-task-allow \
    || { echo "$part carries get-task-allow, which notarization rejects." >&2; exit 1; }
done

out="$PWD/build/release"
mkdir -p "$out"
zip="$out/Callout.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
notarize "$zip"
rm -f "$zip"
xcrun stapler staple "$app"

dmg="$out/Callout-$version.dmg"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Callout.app"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
hdiutil create -volname Callout -srcfolder "$stage" -format UDZO -ov "$dmg" >/dev/null

codesign --sign "$identity" --timestamp "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"

xcrun stapler validate "$dmg"
spctl -a -t open --context context:primary-signature -vv "$dmg"
mount=$(mktemp -d)
hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$dmg" >/dev/null
spctl -a -t exec -vv "$mount/Callout.app" || { hdiutil detach "$mount" >/dev/null; exit 1; }
hdiutil detach "$mount" >/dev/null
echo "Callout $version: $dmg"

[ "$appcast" = yes ] || exit 0

releases=https://github.com/fasouto/callout/releases
build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$app/Contents/Info.plist")
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$app/Contents/Info.plist")
# sparkle:edSignature="…" length="…", the enclosure's two attributes.
signature=$("$sparkle_bin/sign_update" "$dmg")
appcast_file="$out/appcast.xml"
{
  cat <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Callout</title>
    <link>$releases</link>
    <item>
      <title>Callout $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$releases</sparkle:fullReleaseNotesLink>
      <description sparkle:format="markdown"><![CDATA[
EOF
  # A "]]>" in the notes would end the CDATA section early.
  sed 's/]]>/]]]]><![CDATA[>/g' "$notes"
  cat <<EOF
]]></description>
      <enclosure url="$releases/download/v$version/Callout-$version.dmg" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
EOF
} >"$appcast_file"
xmllint --noout "$appcast_file"
echo "Appcast: $appcast_file"
echo "To publish, with both files attached:"
echo "  gh release create v$version \"$dmg\" \"$appcast_file\" --title \"Callout $version\" --notes-file \"$notes\""

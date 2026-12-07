#!/bin/zsh
# Builds build/CodeView.app with swiftc only (no Xcode project, no DerivedData). Apple silicon only.
# Signed with the code signing certificate named SIGN_NAME when the login keychain has one (README: the signing
# certificate, made once by hand), else ad-hoc as before; the build never stops for it and says which in one line.
#   ./build.sh             build
#   ./build.sh install     build, then copy to ~/Applications/CodeView.app (stops if one is already there)
#   ./build.sh sign-check  print the signing line only (no build, no signing)
# SIGN_IDENTITIES and SIGN_IDENTITIES_ALL, when set, stand for the output of `security find-identity -v -p codesigning`
# and of the same without -v (tests only; the keychain is then not asked). The keychain is only ever read, by those
# two commands (and by codesign looking the certificate up). A failed signing with the certificate falls back to ad-hoc.
set -e
HERE=${0:A:h}
SIGN_NAME="CodeView Local Signing"     # the one place of the name; README says it too

# prints the certificate's SHA-1 for SIGN_NAME (exact name, first one; without -v a reason may follow in parentheses,
# "(CSSMERR_TP_NOT_TRUSTED)") in find-identity's output $1, or nothing
sign_hash() {
  print -r -- "$1" | awk -v want="\"$SIGN_NAME\"" '$1 ~ /^[0-9]+\)$/ && $2 ~ /^[0-9A-Fa-f]{40}$/ {
      name = $0; sub(/^[^"]*/, "", name); if (name == want || index(name, want " (") == 1) { print $2; exit } }'
}
SIGN_HASH=$(sign_hash "${SIGN_IDENTITIES-$(security find-identity -v -p codesigning 2>/dev/null || true)}")
if [[ -n $SIGN_HASH ]]; then SIGN_LINE="signed with \"$SIGN_NAME\" ($SIGN_HASH)"
elif [[ -n $(sign_hash "${SIGN_IDENTITIES_ALL-$(security find-identity -p codesigning 2>/dev/null || true)}") ]]; then
  SIGN_LINE="signed ad-hoc (certificate \"$SIGN_NAME\" is in the keychain but not valid for code signing; README: the signing certificate)"
else SIGN_LINE="signed ad-hoc (no code signing certificate \"$SIGN_NAME\" in the keychain; README: the signing certificate)"; fi
if [[ "$1" == "sign-check" ]]; then echo $SIGN_LINE; exit 0; fi

APP=$HERE/build/CodeView.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp $HERE/Icon/AppIcon.icns $APP/Contents/Resources/AppIcon.icns     # made from Icon/AppIcon.svg by tools/make-icon.sh
cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.jui.codeview</string>
  <key>CFBundleName</key><string>CodeView</string>
  <key>CFBundleDisplayName</key><string>コード閲覧</string>
  <key>CFBundleExecutable</key><string>CodeView</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>LSEnvironment</key><dict><key>MallocSpaceEfficient</key><string>1</string></dict>
  <key>NSMicrophoneUsageDescription</key><string>話すためのキーやボタンを押している間だけ、マイクの音を聞き取って文字にし、選んでいるセッションへチャットで送ります。音声は保存せず、この Mac の外へは送りません。</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>話した言葉を、この Mac の中で文字にするために使います。</string>
</dict>
</plist>
PLIST
swiftc -O -target arm64-apple-macos14.0 -module-name CodeView \
  -o $APP/Contents/MacOS/CodeView $HERE/Sources/*.swift -framework AppKit -framework AVFoundation -framework Speech
if [[ -n $SIGN_HASH ]] && ! SIGN_ERR=$(codesign -s $SIGN_HASH --force $APP 2>&1); then
  SIGN_LINE="signed ad-hoc (signing with \"$SIGN_NAME\" failed: ${SIGN_ERR%%$'\n'*}; README: the signing certificate)"
  SIGN_HASH=
fi
[[ -n $SIGN_HASH ]] || codesign -s - --force $APP
echo $SIGN_LINE
echo built $APP

if [[ "$1" == "install" ]]; then
  DEST=$HOME/Applications/CodeView.app
  mkdir -p $HOME/Applications
  if [[ -e $DEST ]]; then
    echo "$DEST がすでにあります。上書きしません（入れ替えるなら先に自分で消してください）。" >&2
    exit 1
  fi
  ditto $APP $DEST
  echo installed $DEST
fi

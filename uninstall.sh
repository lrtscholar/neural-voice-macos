#!/bin/bash
# Cleanly uninstall KokoroVoice v2.0 from macOS.
set -euo pipefail

APP_DEST="/Applications/KokoroVoice.app"
EXT_ID="com.vicnaum.kokorovoice.extension"
PLIST_AGENT="${HOME}/Library/LaunchAgents/com.vicnaum.kokorovoice.prewarm.plist"

echo "==> Stopping running KokoroVoice app and LaunchAgent..."
if [[ -f "$PLIST_AGENT" ]]; then
  launchctl unload "$PLIST_AGENT" 2>/dev/null || true
  rm -f "$PLIST_AGENT"
fi
killall KokoroVoice 2>/dev/null || true
sleep 1

echo "==> Unregistering AudioUnit extension..."
if [[ -d "${APP_DEST}/Contents/PlugIns/KokoroVoiceExtension.appex" ]]; then
  pluginkit -r "${APP_DEST}/Contents/PlugIns/KokoroVoiceExtension.appex" 2>/dev/null || true
fi
pluginkit -e ignore -i "$EXT_ID" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u "$APP_DEST" 2>/dev/null || true

echo "==> Removing ${APP_DEST}..."
rm -rf "$APP_DEST"

echo "==> Resetting default speech voice preferences..."
defaults delete com.apple.speech.voice.prefs SelectedVoiceName 2>/dev/null || true
defaults delete com.apple.speech.voice.prefs SelectedVoiceID 2>/dev/null || true
defaults delete com.apple.speech.voice.prefs SelectedVoiceCreator 2>/dev/null || true
killall cfprefsd AXVisualSupportAgent MauiAUSP 2>/dev/null || true

echo "KokoroVoice uninstalled cleanly."
echo "(Your personal config at ~/Library/Application Support/KokoroVoice/config.json was preserved; remove manually if desired.)"

#!/bin/bash
# Turnkey macOS-only installer for KokoroVoice v2.2 (Native Mac Edition)
# - 100% Native Swift + MLX/Metal (zero Python, zero localhost server, zero network)
# - Apple Silicon (arm64), macOS 15+, Xcode 16+/26+/27+
#
# Usage:
#   ./install.sh                  # Build, install, register, configure default voice, self-test
#   ./install.sh --with-prewarm   # Also install a Login LaunchAgent to keep Menu Bar & AudioUnit warm
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

WITH_PREWARM=0
for arg in "$@"; do
  case "$arg" in
    --with-prewarm) WITH_PREWARM=1 ;;
    -h|--help)
      echo "Usage: $0 [--with-prewarm]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

APP_NAME="KokoroVoice.app"
APP_DEST="/Applications/${APP_NAME}"
DERIVED_DATA="${SCRIPT_DIR}/.build/DerivedData"
RELEASE_APP="${DERIVED_DATA}/Build/Products/Release/${APP_NAME}"
EXT_ID="com.vicnaum.kokorovoice.extension"
DEFAULT_VOICE_NAME="Kokoro Heart Natural"
DEFAULT_VOICE_FULL_ID="${EXT_ID}.com.vicnaum.kokorovoice.heart_natural"
# Apple FourCharCode 'meow' (0x6d656f77) for Maui/AVSpeechSynthesisProviderAudioUnit voices
MAUI_CREATOR="1835364215"

echo "==> 1/7 Checking Apple Silicon, macOS 15+, Xcode, MetalToolchain, and xcodegen..."
if [[ "$(uname -m)" != "arm64" ]]; then
  echo "ERROR: KokoroVoice Native Mac Edition requires Apple Silicon (arm64)." >&2
  exit 1
fi

MACOS_MAJOR="$(sw_vers -productVersion | awk -F. '{print $1}')"
if [[ "$MACOS_MAJOR" -lt 15 ]]; then
  echo "ERROR: macOS 15.0+ required (detected $(sw_vers -productVersion))." >&2
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "ERROR: Xcode command-line tools not found. Install Xcode from the App Store." >&2
  exit 1
fi

# Verify MetalToolchain is installed (Xcode 16+/26+/27+ ships Metal compiler as a separate component)
if ! xcrun -find metal >/dev/null 2>&1; then
  echo "    MetalToolchain not found — downloading via xcodebuild..."
  xcodebuild -downloadComponent MetalToolchain
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  if [[ -x /opt/homebrew/bin/xcodegen ]]; then
    export PATH="/opt/homebrew/bin:$PATH"
  else
    echo "    Installing xcodegen via Homebrew..."
    brew install xcodegen
  fi
fi

echo "==> 2/7 Preparing Kokoro-82M FP32 weights & 28-speaker voices.npz..."
mkdir -p Resources
EXISTING_RESOURCES="/Users/lemarothompson/Downloads/KokoroVoice/Resources"
if [[ ! -f "Resources/kokoro-v1_0.safetensors" || ! -f "Resources/voices.npz" ]]; then
  if [[ -f "${EXISTING_RESOURCES}/kokoro-v1_0.safetensors" && -f "${EXISTING_RESOURCES}/voices.npz" ]]; then
    echo "    Reusing existing local weights from ${EXISTING_RESOURCES}..."
    cp -c "${EXISTING_RESOURCES}/kokoro-v1_0.safetensors" Resources/kokoro-v1_0.safetensors 2>/dev/null \
      || cp "${EXISTING_RESOURCES}/kokoro-v1_0.safetensors" Resources/kokoro-v1_0.safetensors
    cp -c "${EXISTING_RESOURCES}/voices.npz" Resources/voices.npz 2>/dev/null \
      || cp "${EXISTING_RESOURCES}/voices.npz" Resources/voices.npz
  else
    ./download_models.sh
  fi
else
  echo "    Weights already present in Resources/."
fi

echo "==> 3/7 Generating KokoroVoice.xcodeproj via xcodegen..."
xcodegen generate

echo "==> 4/7 Building Release app v2.2.0 (22) (ad-hoc signed, ENABLE_HARDENED_RUNTIME=NO)..."
# Seed SPM SourcePackages from existing local KokoroVoice checkout if available to skip redundant clones
SPM_CACHE_SRC="/Users/lemarothompson/Downloads/KokoroVoice/.build/DerivedData/SourcePackages"
SPM_EXTRA_ARGS=()
if [[ -d "${SPM_CACHE_SRC}/checkouts" && ! -d "${DERIVED_DATA}/SourcePackages/checkouts" ]]; then
  mkdir -p "${DERIVED_DATA}"
  cp -cR "${SPM_CACHE_SRC}" "${DERIVED_DATA}/SourcePackages" 2>/dev/null \
    || cp -R "${SPM_CACHE_SRC}" "${DERIVED_DATA}/SourcePackages"
fi

xcodebuild \
  -project KokoroVoice.xcodeproj \
  -scheme KokoroVoice \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  -destination 'platform=macOS' \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGNING_REQUIRED=YES \
  CODE_SIGNING_ALLOWED=YES \
  DEVELOPMENT_TEAM="" \
  PROVISIONING_PROFILE_SPECIFIER="" \
  ENABLE_HARDENED_RUNTIME=NO \
  SWIFT_ENABLE_EXPLICIT_MODULES=NO \
  build

echo "==> 5/7 Installing ${APP_DEST} and verifying ad-hoc signatures (no runtime flag)..."
killall KokoroVoice 2>/dev/null || true
sleep 1

pluginkit -r "${RELEASE_APP}/Contents/PlugIns/KokoroVoiceExtension.appex" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u "$RELEASE_APP" 2>/dev/null || true

rm -rf "$APP_DEST"
ditto "$RELEASE_APP" "$APP_DEST"

for fw in "${APP_DEST}/Contents/Frameworks/"*.framework; do
  codesign --force --sign - "$fw"
done
codesign --force --sign - \
  --entitlements "${SCRIPT_DIR}/Extension/KokoroVoiceExtension.entitlements" \
  "${APP_DEST}/Contents/PlugIns/KokoroVoiceExtension.appex"
codesign --force --sign - \
  --entitlements "${SCRIPT_DIR}/App/KokoroVoice.entitlements" \
  "$APP_DEST"
codesign --verify --deep --strict "$APP_DEST"

echo "==> 6/7 Registering AudioUnit extension & dynamically setting default macOS voice..."
mkdir -p "${HOME}/Library/Application Support/KokoroVoice"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f "$APP_DEST"
pluginkit -a "${APP_DEST}/Contents/PlugIns/KokoroVoiceExtension.appex"
pluginkit -e use -i "$EXT_ID" || true

open -g "$APP_DEST"
sleep 3
killall axassetsd AXVisualSupportAgent MauiAUSP 2>/dev/null || true
sleep 2
open -g "$APP_DEST"
sleep 2

echo "    PlugInKit registration:"
pluginkit -m -v | grep -i kokoro || echo "    WARNING: Extension not listed — try: sudo killall coreaudiod && open ${APP_DEST}"

# Dynamically resolve VoiceNumericID via AppKit (no hardcoded magic number)
DYNAMIC_VOICE_ID="$(swift -e "import AppKit; let a = NSSpeechSynthesizer.attributes(forVoice: .init(rawValue: \"${DEFAULT_VOICE_FULL_ID}\")); print((a[.init(rawValue: \"VoiceNumericID\")] as? Int) ?? 0)" 2>/dev/null || echo 0)"
if [[ "${DYNAMIC_VOICE_ID}" != "0" && -n "${DYNAMIC_VOICE_ID}" ]]; then
  defaults write com.apple.speech.voice.prefs SelectedVoiceName -string "$DEFAULT_VOICE_NAME"
  defaults write com.apple.speech.voice.prefs SelectedVoiceID -int "$DYNAMIC_VOICE_ID"
  defaults write com.apple.speech.voice.prefs SelectedVoiceCreator -int "$MAUI_CREATOR"
  killall cfprefsd 2>/dev/null || true
  echo "    Default voice set dynamically: ${DEFAULT_VOICE_NAME} (VoiceNumericID=${DYNAMIC_VOICE_ID})"
else
  echo "    WARNING: Could not resolve VoiceNumericID for ${DEFAULT_VOICE_FULL_ID}"
fi

if [[ "$WITH_PREWARM" -eq 1 ]]; then
  AGENT_DIR="${HOME}/Library/LaunchAgents"
  AGENT_PLIST="${AGENT_DIR}/com.vicnaum.kokorovoice.prewarm.plist"
  mkdir -p "$AGENT_DIR"
  cat > "$AGENT_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.vicnaum.kokorovoice.prewarm</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/open</string>
    <string>-g</string>
    <string>${APP_DEST}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
PLIST
  launchctl unload "$AGENT_PLIST" 2>/dev/null || true
  launchctl load "$AGENT_PLIST"
  echo "    Installed login pre-warm LaunchAgent at ${AGENT_PLIST}"
fi

echo "==> 7/7 Running automatic live synthesis self-test..."
swift - <<'SWIFT'
import AVFoundation
import Foundation

final class SelfTestRunner: NSObject, AVSpeechSynthesizerDelegate {
    let synth = AVSpeechSynthesizer()
    var target: AVSpeechUtterance?
    var finished = false
    override init() { super.init(); synth.delegate = self }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        if u === target { finished = true }
    }
    func run(voice: AVSpeechSynthesisVoice) {
        let utt = AVSpeechUtterance(string: "Kokoro Voice two point zero is ready on Apple Silicon.")
        utt.voice = voice
        target = utt
        let t0 = CFAbsoluteTimeGetCurrent()
        var firstAudio: CFAbsoluteTime?
        var frames: AVAudioFrameCount = 0
        var sr: Double = 0
        var peak: Float = 0
        var gotZero = false

        synth.write(utt) { buf in
            guard let pcm = buf as? AVAudioPCMBuffer else { return }
            if pcm.frameLength > 0 {
                if firstAudio == nil { firstAudio = CFAbsoluteTimeGetCurrent() }
                sr = pcm.format.sampleRate
                frames += pcm.frameLength
                if let ch = pcm.floatChannelData?[0] {
                    for i in 0..<Int(pcm.frameLength) {
                        let a = abs(ch[i])
                        if a > peak { peak = a }
                    }
                }
            } else {
                gotZero = true
            }
        }
        let deadline = Date().addingTimeInterval(30)
        while !(finished && gotZero) && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        let wall = CFAbsoluteTimeGetCurrent() - t0
        let ttfa = ((firstAudio ?? CFAbsoluteTimeGetCurrent()) - t0) * 1000.0
        let dur = Double(frames) / max(sr, 1)
        let rtf = wall / max(dur, 0.001)
        print(String(format: "SELF_TEST: sr=%.0fHz frames=%u dur=%.2fs TTFA=%.1fms RTF=%.4f peak=%.4f", sr, frames, dur, ttfa, rtf, peak))
        if frames == 0 || sr != 24000 || peak <= 0.01 || peak > 1.0 {
            fputs("ERROR: Self-test failed audio assertions!\n", stderr)
            exit(1)
        }
    }
}

let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.identifier.hasPrefix("com.vicnaum.kokorovoice.") }
print("REGISTERED_VOICES=\(voices.count)")
for v in voices { print("  - \(v.name) [\(v.identifier)] (\(v.language))") }
guard voices.count == 9, let heart = voices.first(where: { $0.identifier.hasSuffix(".heart_natural") }) else {
    fputs("ERROR: Expected 9 registered Kokoro voices including heart_natural!\n", stderr)
    exit(1)
}
SelfTestRunner().run(voice: heart)
SWIFT

echo
echo "KokoroVoice v2.2.0 (22) installed and verified!"
echo "Open System Settings -> Accessibility -> Spoken Content -> System voice -> ${DEFAULT_VOICE_NAME}"

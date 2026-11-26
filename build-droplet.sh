#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [[ -z "${DEVELOPER_DIR:-}" ]] && [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

if [[ -z "${SDKROOT:-}" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]] && [[ ! -d "/Applications/Xcode.app" ]]; then
  export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

ARCH="${1:-universal}"
KIT_BUILD="$SCRIPT_DIR/sdk/Scripts/build-droplet.sh"
KIT_VALIDATE="$SCRIPT_DIR/sdk/Scripts/validate-droplet.sh"
ICON_GENERATOR="$SCRIPT_DIR/Scripts/generate_icon.swift"
BUILT_BUNDLE="$SCRIPT_DIR/.build/QuickTunnel.droplet"
OUTPUT_BUNDLE="$SCRIPT_DIR/QuickTunnel.droplet"
OUTPUT_ZIP="$SCRIPT_DIR/QuickTunnel.droplet.zip"

if [[ ! -x "$KIT_BUILD" ]]; then
  echo "ERROR: No se encontró el script oficial de DroppyKit en $KIT_BUILD" >&2
  exit 1
fi

echo "==> 1. Generando ícono nativo macOS Liquid Glass (.iconset -> QuickTunnel.icns)..."
swift "$ICON_GENERATOR" "$SCRIPT_DIR"

echo "==> 2. Compilando QuickTunnel.droplet + DroppySystemCore ($ARCH) con DroppyKit..."
"$KIT_BUILD" --arch "$ARCH"

echo "==> 3. Integrando QuickTunnel.icns y metadatos en Info.plist..."
cp "$SCRIPT_DIR/QuickTunnel.icns" "$BUILT_BUNDLE/Contents/Resources/QuickTunnel.icns"
PLIST="$BUILT_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string QuickTunnel" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIconName string QuickTunnel" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :NSLocalNetworkUsageDescription" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string Quick Tunnel needs local network access to serve files and generate QR links accessible from devices on your Wi-Fi network." "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :NSHumanReadableCopyright" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :NSHumanReadableCopyright string Made by Dsa — Copyright © 2026 Dsa" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :CFBundleGetInfoString" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :CFBundleGetInfoString string Quick Tunnel 1.0.0 — Made by Dsa (com.dsa.droppy.quicktunnel)" "$PLIST"

echo "==> 4. Firmando bundle con codesign (--force --deep --sign -)..."
xcrun codesign --force --deep --sign - "$BUILT_BUNDLE"
xattr -cr "$BUILT_BUNDLE" 2>/dev/null || true

echo "==> 5. Verificando firma digital..."
xcrun codesign --verify --deep --strict --verbose=2 "$BUILT_BUNDLE"

echo "==> 6. Copiando paquete final a $OUTPUT_BUNDLE..."
rm -rf "$OUTPUT_BUNDLE"
ditto "$BUILT_BUNDLE" "$OUTPUT_BUNDLE"
xattr -cr "$OUTPUT_BUNDLE" 2>/dev/null || true

echo "==> 7. Ejecutando validación oficial de DroppyKit..."
"$KIT_VALIDATE" --bundle "$OUTPUT_BUNDLE"

echo "==> 8. Empaquetando archivo de prueba $OUTPUT_ZIP..."
rm -f "$OUTPUT_ZIP"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$OUTPUT_BUNDLE" "$OUTPUT_ZIP"

echo
echo "✅ QuickTunnel.droplet listo en: $OUTPUT_BUNDLE"
echo "📦 Archivo ZIP listo en:         $OUTPUT_ZIP"

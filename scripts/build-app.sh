#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="VikuTask"
EXECUTABLE_NAME="VikuTask"
BUNDLE_ID="dev.k0ld1r.vikutask"
DIST_APP="$ROOT_DIR/dist/$APP_NAME.app"
INSTALL_APP="${1-/Applications/$APP_NAME.app}"

CACHE_BASE="/tmp/vikunja-build-cache"
mkdir -p "$CACHE_BASE/tmp" "$CACHE_BASE/clang" "$CACHE_BASE/swiftpm"

echo "==> Building release binary..."
export TMPDIR="$CACHE_BASE/tmp"
export CLANG_MODULE_CACHE_PATH="$CACHE_BASE/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_BASE/swiftpm"

if [[ -z "${SDKROOT:-}" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]] && [[ ! -d "/Applications/Xcode.app" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

cd "$ROOT_DIR"
swift build -c release --disable-sandbox
BIN_PATH="$(swift build -c release --disable-sandbox --show-bin-path)"
EXECUTABLE_PATH="$BIN_PATH/$EXECUTABLE_NAME"

if [[ ! -f "$EXECUTABLE_PATH" ]]; then
    echo "Error: Built executable not found at $EXECUTABLE_PATH" >&2
    exit 1
fi

echo "==> Generating AppIcon.icns..."
ICON_WORK="$CACHE_BASE/icon"
rm -rf "$ICON_WORK"
mkdir -p "$ICON_WORK"
ICNS_PATH="$ICON_WORK/AppIcon.icns"

swift - "$ICNS_PATH" <<'SWIFT'
import AppKit
import Foundation
import ImageIO

let outPath = CommandLine.arguments[1]
let pixelSizes = [16, 32, 128, 256, 512, 1024]

func renderIconImage(size: Int) -> CGImage? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        NSColor(calibratedRed: 0.12, green: 0.45, blue: 0.96, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.05, green: 0.27, blue: 0.72, alpha: 1.0).cgColor
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle inner highlight border
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    // White checkmark glyph
    let checkPath = CGMutablePath()
    checkPath.move(to: CGPoint(x: s * 0.28, y: s * 0.50))
    checkPath.addLine(to: CGPoint(x: s * 0.44, y: s * 0.34))
    checkPath.addLine(to: CGPoint(x: s * 0.73, y: s * 0.66))

    ctx.saveGState()
    ctx.addPath(checkPath)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(max(2.0, s * 0.105))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage
}

let outURL = URL(fileURLWithPath: outPath)
guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, "com.apple.icns" as CFString, pixelSizes.count, nil) else {
    fputs("Failed to create ICNS destination\n", stderr)
    exit(1)
}
for size in pixelSizes {
    guard let image = renderIconImage(size: size) else {
        fputs("Failed to render icon size \(size)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
}
if !CGImageDestinationFinalize(dest) {
    fputs("Failed to finalize ICNS\n", stderr)
    exit(1)
}
SWIFT

echo "==> Assembling $DIST_APP..."
rm -rf "$DIST_APP"
mkdir -p "$DIST_APP/Contents/MacOS" "$DIST_APP/Contents/Resources"

cp "$EXECUTABLE_PATH" "$DIST_APP/Contents/MacOS/$EXECUTABLE_NAME"
chmod +x "$DIST_APP/Contents/MacOS/$EXECUTABLE_NAME"
cp "$ICNS_PATH" "$DIST_APP/Contents/Resources/AppIcon.icns"

# Copy SwiftPM resource bundle and .lproj tables directly into Contents/Resources
RESOURCE_BUNDLE="$BIN_PATH/VikuTask_VikuTask.bundle"
if [[ -d "$RESOURCE_BUNDLE" ]]; then
    cp -R "$RESOURCE_BUNDLE" "$DIST_APP/Contents/Resources/"
fi
cp -R "$ROOT_DIR/Sources/VikuTask/Resources/en.lproj" "$DIST_APP/Contents/Resources/"
cp -R "$ROOT_DIR/Sources/VikuTask/Resources/ru.lproj" "$DIST_APP/Contents/Resources/"

cat > "$DIST_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSUserNotificationsUsageDescription</key>
    <string>VikuTask sends local macOS notifications for your task reminders.</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$DIST_APP"
echo "==> Built $DIST_APP"

if [[ -n "$INSTALL_APP" ]]; then
    echo "==> Installing to $INSTALL_APP..."
    rm -rf "$INSTALL_APP"
    cp -R "$DIST_APP" "$INSTALL_APP"
    codesign --force --deep --sign - "$INSTALL_APP"
    echo "==> Installed $INSTALL_APP"
fi

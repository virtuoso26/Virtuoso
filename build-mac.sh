#!/bin/sh
# Сборка Виртуоза для macOS. Нужны только инструменты командной строки Apple: xcode-select --install
# Результат: dist/Virtuoso.app (Apple Silicon и Intel) и dist/lessons. Всё создаётся рядом со скриптом.
# Этот же файл лежит в папке source архива релиза: там программа собирается рядом с папкой lessons.
set -e
cd "$(dirname "$0")"

DEFAULT_VERSION=
if [ -f src/mac/Virtuoso.swift ]; then
    SRC=src/mac; ICON=src/logo.ico; LESSONS=lessons; OUT=dist
else
    SRC=.; ICON=logo.ico; LESSONS=../lessons; OUT=..
fi
VERSION=${VERSION:-$DEFAULT_VERSION}
VERSION=${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')}
VERSION=${VERSION:-0}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
swiftc -O -target arm64-apple-macos11 -o "$TMP/arm64" "$SRC/Virtuoso.swift"
swiftc -O -target x86_64-apple-macos10.15 -o "$TMP/x86_64" "$SRC/Virtuoso.swift"

APP="$OUT/Virtuoso.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/en.lproj" "$APP/Contents/Resources/ru.lproj"
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/Virtuoso"
cp -R "$LESSONS" "$APP/Contents/Resources/lessons" # запасная копия: уроки рядом с программой важнее
swift "$SRC/icon.swift" "$ICON" "$TMP/Virtuoso.iconset"
iconutil -c icns "$TMP/Virtuoso.iconset" -o "$APP/Contents/Resources/Virtuoso.icns"
printf 'CFBundleName = "Virtuoso";\n' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"
printf 'CFBundleName = "Виртуоз";\n' > "$APP/Contents/Resources/ru.lproj/InfoPlist.strings"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>Virtuoso</string>
    <key>CFBundleIconFile</key><string>Virtuoso</string>
    <key>CFBundleIdentifier</key><string>io.github.virtuoso26.Virtuoso</string>
    <key>CFBundleName</key><string>Virtuoso</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
    <key>LSMinimumSystemVersion</key><string>10.15</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
codesign --force --sign - "$APP" # подпись «для себя»: без неё программа не запустится на Apple Silicon

if [ "$OUT" = dist ]; then
    rm -rf dist/lessons
    cp -R lessons dist/lessons
fi
echo "Готово: $APP (версия $VERSION)"

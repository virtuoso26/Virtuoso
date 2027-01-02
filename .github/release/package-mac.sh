#!/bin/sh
# Архив релиза для macOS (вызывается из release.yml): package-mac.sh v1.2.0
# Создаёт Virtuoso-<тег>-macOS.zip в корне репозитория.
set -e
cd "$(dirname "$0")/../.."
TAG=${1:?укажите тег релиза, например v1.2.0}
VERSION=${TAG#v}
VERSION="$VERSION" ./build-mac.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
ROOT="$TMP/Virtuoso"
mkdir -p "$ROOT/source"
ditto dist/Virtuoso.app "$ROOT/Virtuoso.app"
cp -R lessons "$ROOT/lessons"
cp src/mac/Virtuoso.swift src/mac/icon.swift src/logo.ico build-mac.sh "$ROOT/source/"
# в архиве нет git, поэтому номер версии записывается в сам скрипт сборки
sed -i '' "s/^DEFAULT_VERSION=.*/DEFAULT_VERSION=$VERSION/" "$ROOT/source/build-mac.sh"
cp .github/release/first-run-mac.txt "$ROOT/Первый запуск.txt"
cp LICENSE "$ROOT/"

rm -f "Virtuoso-$TAG-macOS.zip"
ditto -c -k --norsrc --noextattr --keepParent "$ROOT" "Virtuoso-$TAG-macOS.zip"
echo "Готово: Virtuoso-$TAG-macOS.zip"

#!/bin/zsh
set -e
APP="$HOME/Desktop/HubWork.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp painel.html "$APP/Contents/Resources/painel.html"
cp main.swift "$APP/Contents/Resources/main.swift"
swiftc -O main.swift -o "$APP/Contents/MacOS/HubWork"
chmod +x "$APP/Contents/MacOS/HubWork"
xattr -cr "$APP" || true
codesign --force --deep --sign - --identifier com.hubwork.app "$APP" || true
echo "HubWork pronto em $APP"

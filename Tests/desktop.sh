#!/bin/bash
set -eu
[[ "$GITHUB_ACTIONS" == true && "$RUNNER_ENVIRONMENT" == github-hosted && "$RUNNER_OS" == macOS ]]
mkdir -p build/desktop build/Applications
mv build/UITests/Release/Orbit.app build/Applications/
folder="$PWD/build/Applications"
app="$folder/Orbit.app"
codesign --verify --deep --strict "$app"
swiftc Tests/AppIcon.swift -o build/icon
defaults write com.apple.dock persistent-apps -array
for bundle in /System/Applications/Launchpad.app /Applications/Safari.app "$app" /System/Applications/Messages.app /System/Applications/Calendar.app; do
    if [[ -d "$bundle" ]]; then
        defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-type</key><string>file-tile</string><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$bundle/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"
    fi
done
defaults write com.apple.dock show-recents -bool false
defaults write com.apple.dock autohide -bool false
defaults write com.apple.dock tilesize -int 88
defaults write com.apple.dock orientation -string bottom
defaults write com.apple.finder FXPreferredViewStyle -string icnv
defaults write -g AppleInterfaceStyleSwitchesAutomatically -bool false
for style in light dark; do
    if [[ $style == dark ]]; then
        defaults write -g AppleInterfaceStyle -string Dark
        defaults write -g AppleIconAppearanceTheme -string RegularDark
    else
        defaults delete -g AppleInterfaceStyle 2>/dev/null || true
        defaults write -g AppleIconAppearanceTheme -string RegularLight
    fi
    killall Dock Finder || true
    sleep 5
    open "$folder"
    sleep 2
    osascript - "$folder" <<'APPLESCRIPT' || true
on run argv
    with timeout of 8 seconds
        tell application "Finder"
            activate
            set w to front Finder window
            set target of w to (POSIX file (item 1 of argv) as alias)
            set current view of w to icon view
            set bounds of w to {192, 95, 832, 505}
            set sidebar width of w to 156
            set opts to icon view options of w
            set arrangement of opts to not arranged
            set icon size of opts to 196
            set text size of opts to 15
            set position of first item of (target of w) to {235, 160}
        end tell
    end timeout
end run
APPLESCRIPT
    sleep 3
    build/icon "$app" "build/desktop/appkit-$style.png"
    /usr/sbin/screencapture -x -m "build/desktop/desktop-$style.png" || echo 'Display capture unavailable'
done

#!/bin/zsh
# Builds TodoNote.app. With --install, also replaces /Applications/TodoNote.app with it.
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --disable-sandbox
bin=$(swift build -c release --disable-sandbox --show-bin-path)
app=.build/TodoNote.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$bin/TodoNote" "$app/Contents/MacOS/TodoNote"
cp "$bin/todo-note" "$app/Contents/Helpers/todo-note"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.razepriv.todo-note</string>
  <key>CFBundleName</key><string>Todo Note</string>
  <key>CFBundleExecutable</key><string>TodoNote</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app/Contents/Helpers/todo-note"
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  installed=/Applications/TodoNote.app
  folder=${installed:h}
  staging=$folder/.TodoNote-new-$$.app
  retired=$folder/.TodoNote-old-$$.app
  installedNew=0
  # Runs however the script ends. Once the new app is in place the old one is deleted; before that, the old one goes back.
  cleanUp() {
    if (( installedNew )); then
      rm -rf "$retired"
    elif [[ -e "$retired" && ! -e "$installed" ]]; then
      mv "$retired" "$installed"
    fi
    rm -rf "$staging"
  }
  trap cleanUp EXIT
  trap 'exit 1' INT TERM HUP

  # Copies built before the app had an identifier of its own were called local.todo-note.
  if [[ -e "$installed" && "$(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null)" != (io.github.razepriv|local).todo-note ]]; then
    echo "$installed is a different app, so nothing was installed." >&2
    exit 1
  fi
  # Copied before anything that runs is stopped, so a failed copy leaves the old app running.
  cp -R "$app" "$staging"

  running() { pgrep -f "^$installed/Contents/MacOS/TodoNote" > /dev/null; }
  if running; then
    # The app quits properly when it is asked to stop. Stopping an agent can take 8 seconds.
    pkill -TERM -f "^$installed/Contents/MacOS/TodoNote" || true
    for _ in {1..75}; do running || break; sleep 0.2; done
    if running; then
      echo "$installed is still running after 15 seconds, so nothing was changed." >&2
      exit 1
    fi
  fi
  if [[ -e "$installed" ]]; then mv "$installed" "$retired"; fi
  mv "$staging" "$installed"
  installedNew=1
  rm -rf "$retired"
  echo "Installed $installed"
fi

#!/bin/zsh
# Builds TodoNote.app. With --install, also copies it to /Applications.
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --disable-sandbox
bin=$(swift build -c release --disable-sandbox --show-bin-path)
app=.build/TodoNote.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
cp "$bin/TodoNote" "$app/Contents/MacOS/TodoNote"
cp "$bin/todo-note" "$app/Contents/Helpers/todo-note"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.todo-note</string>
  <key>CFBundleName</key><string>Todo Note</string>
  <key>CFBundleExecutable</key><string>TodoNote</string>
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
  if [[ -e "$installed" && "$(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null)" != local.todo-note ]]; then
    echo "$installed is a different app, so nothing was installed." >&2
    exit 1
  fi
  # The app quits properly when it is asked to stop, and needs a moment if an agent is running.
  if pkill -TERM -f "^$installed/Contents/MacOS/TodoNote"; then
    for _ in {1..50}; do pgrep -f "^$installed/Contents/MacOS/TodoNote" > /dev/null || break; sleep 0.2; done
  fi
  rm -rf "$installed"
  cp -R "$app" "$installed"
  echo "Installed $installed"
fi

#!/bin/zsh
# Builds "build/Starmap Wiki.app". It opens the working copy of the Starmap folder, not the original.
# ./build.sh ~/Documents/Starmap makes an app for that folder instead, and moves it to Applications.
# The two have their own settings and backups.
set -eu
folder=${1:+${1:A}}
cd "${0:A:h}"
[[ -z $folder || -d $folder/Pages ]] || { echo "There are no Pages in $folder"; exit 1; }
id=local.starmap-wiki backups=
[[ -n $folder ]] || { id+=.copy; backups="<key>STARMAP_BACKUPS</key><string>$PWD/build/Backups</string>" }
blood=${BLOOD:-$(command -v blood || echo ~/.blood/bin/blood)}
# Blood looks in /usr/local first, where an old Intel LLVM can be in the way.
[[ -n ${BLOOD_LIBLLVM:-} ]] || for lib in /opt/homebrew/opt/llvm@20/lib/libLLVM.dylib(N); do export BLOOD_LIBLLVM=$lib; done

[[ -d editor/node_modules ]] || (cd editor && npm ci)
(cd editor && npm run -s build)

app="build/Starmap Wiki.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/editor"
$blood build app.main -o "$app/Contents/MacOS/StarmapWiki"
cp editor/dist/{index.html,scratchpad.html,page.css,page.js,scratchpad.js} "$app/Contents/Resources/editor/"
# Drawing the icon takes a while, so it is only done after a change.
[[ build/icon.icns -nt app/icon.swift ]] || swift app/icon.swift build/icon.icns
cp build/icon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>StarmapWiki</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>Starmap Wiki</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleDevelopmentRegion</key><string>en_CA</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDocumentsFolderUsageDescription</key><string>The Starmap folder is in Documents.</string>
<key>LSEnvironment</key><dict><key>STARMAP_ROOT</key><string>${folder:-$PWD/Starmap copy}</string>$backups</dict>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
if [[ -n $folder ]]; then
    rm -rf "/Applications/Starmap Wiki.app"
    mv "$app" /Applications/
    echo "Moved it to Applications"
fi

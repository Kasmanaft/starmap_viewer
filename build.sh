#!/bin/zsh
# Builds "build/Starmap Wiki.app". It opens the working copy of the Starmap folder, not the original.
set -eu
cd "${0:A:h}"
blood=${BLOOD:-$(command -v blood || echo ~/.blood/bin/blood)}
# Blood looks in /usr/local first, where an old Intel LLVM can be in the way.
[[ -n ${BLOOD_LIBLLVM:-} ]] || for lib in /opt/homebrew/opt/llvm@20/lib/libLLVM.dylib(N); do export BLOOD_LIBLLVM=$lib; done

[[ -d editor/node_modules ]] || (cd editor && npm ci)
(cd editor && npm run -s build)

app="build/Starmap Wiki.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/editor"
$blood build app.main -o "$app/Contents/MacOS/StarmapWiki"
cp editor/dist/{index.html,page.css,page.js} "$app/Contents/Resources/editor/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>StarmapWiki</string>
<key>CFBundleIdentifier</key><string>local.starmap-wiki</string>
<key>CFBundleName</key><string>Starmap Wiki</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleDevelopmentRegion</key><string>en_CA</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSEnvironment</key><dict><key>STARMAP_ROOT</key><string>$PWD/Starmap copy</string></dict>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"

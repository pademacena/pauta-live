#!/bin/zsh
# Builds Pauta.app with the Command Line Tools only (no Xcode needed).
set -e
cd "${0:A:h}"
rm -rf build/nova && APP=build/nova/Pauta.app/Contents
mkdir -p $APP/MacOS
swiftc -O -swift-version 5 -target arm64-apple-macos26.0 Sources/*.swift -o $APP/MacOS/Pauta
cat > $APP/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.opaulodev.pauta</string>
<key>CFBundleName</key><string>Pauta</string>
<key>CFBundleExecutable</key><string>Pauta</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.0</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>Pauta listens to the call audio to create captions and translation. Audio is not recorded and does not leave this Mac.</string>
<key>NSMicrophoneUsageDescription</key><string>If you turn this on, Pauta listens to your voice to follow both sides of the conversation.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Pauta transcribes the conversation on this Mac.</string>
<key>NSLocalNetworkUsageDescription</key><string>Pauta connects to a model server on your local network if you add one.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
for l in en pt-BR; do mkdir -p $APP/Resources/$l.lproj; done
cat > $APP/Resources/pt-BR.lproj/InfoPlist.strings <<P
NSAudioCaptureUsageDescription = "A Pauta ouve o som da chamada para criar a legenda e a tradução. O áudio não é gravado nem sai do Mac.";
NSMicrophoneUsageDescription = "A Pauta ouve a sua voz, se você ligar essa opção, para entender os dois lados da conversa.";
NSSpeechRecognitionUsageDescription = "A Pauta transcreve a conversa no próprio Mac.";
NSLocalNetworkUsageDescription = "A Pauta acessa um servidor de modelos na sua rede local, se você adicionar um.";
P
# Local signature. Pinning the requirement to the identifier avoids asking for permissions again after every build.
codesign --force --sign - --identifier com.opaulodev.pauta -r='designated => identifier "com.opaulodev.pauta"' build/nova/Pauta.app
[[ $1 == --test ]] && { echo "Ready: $PWD/build/nova/Pauta.app"; exit; }
# Swaps the whole folder, so a running Pauta is not killed.
rm -rf build/Pauta.app; mv build/nova/Pauta.app build/Pauta.app
echo "Ready: $PWD/build/Pauta.app"

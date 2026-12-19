#!/bin/bash
# 比べるための実行 (main.swift) を、アプリの投稿を作る処理と一緒にコンパイルし、PCC を呼べる署名の .app にする。
# Xcode 27 (Swift 6.4 以降) の入った macOS 27 の Mac で、リポジトリの直下から実行する。使い方は README.md
#   bash tools/gut-post-comparison/build.sh <出力の .app のパス>
# 署名には次の環境変数が要る (PCC の entitlement を持つ App ID の開発用 profile と、その profile に入っている証明書):
#   PCC_PROFILE  : macOS の開発用 provisioning profile のパス
#   PCC_IDENTITY : 署名に使う証明書の SHA-1 (security find-identity -v -p codesigning の 40 桁)
set -euo pipefail

app_path=$1
: "${PCC_PROFILE:?PCC_PROFILE に provisioning profile のパスを入れる}"
: "${PCC_IDENTITY:?PCC_IDENTITY に署名の証明書の SHA-1 を入れる}"

work_dir=$(mktemp -d)
security cms -D -i "$PCC_PROFILE" > "$work_dir/profile.plist"
app_identifier=$(plutil -extract Entitlements.com\\.apple\\.application-identifier raw "$work_dir/profile.plist")
team_identifier=$(plutil -extract Entitlements.com\\.apple\\.developer\\.team-identifier raw "$work_dir/profile.plist")
bundle_identifier=${app_identifier#"$team_identifier".}

mkdir -p "$app_path/Contents/MacOS"
# アプリの target と同じ並行性の設定 (Kingram.xcodeproj の SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor・SWIFT_APPROACHABLE_CONCURRENCY = YES) でコンパイルする
xcrun swiftc -O -swift-version 6 -default-isolation MainActor \
  -enable-upcoming-feature NonisolatedNonsendingByDefault -enable-upcoming-feature InferIsolatedConformances \
  -o "$app_path/Contents/MacOS/gut-post-comparison" \
  tools/gut-post-comparison/main.swift \
  Kingram/GutPost/GutPost.swift Kingram/GutPost/GutPostAuthor.swift Kingram/GutPost/GutPostSource.swift \
  Kingram/GutPost/GutPostWriter.swift Kingram/GutPost/PrivateCloudComputeGutPostWriter.swift \
  Kingram/Server/KingramServer.swift Kingram/Models/StoolForm.swift Kingram/Privacy/AIConsent.swift \
  Kingram/Master/Bacterium.swift Kingram/Master/Master.swift Kingram/Master/Food.swift Kingram/Master/Effect.swift \
  Kingram/Master/Metabolite.swift Kingram/Master/Nutrient.swift

cat > "$app_path/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_identifier</string>
<key>CFBundleExecutable</key><string>gut-post-comparison</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>27.0</string>
</dict></plist>
PLIST
cat > "$work_dir/entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.application-identifier</key><string>$app_identifier</string>
<key>com.apple.developer.team-identifier</key><string>$team_identifier</string>
<key>com.apple.developer.private-cloud-compute</key><true/>
</dict></plist>
PLIST
cp "$PCC_PROFILE" "$app_path/Contents/embedded.provisionprofile"
codesign -f -s "$PCC_IDENTITY" --entitlements "$work_dir/entitlements.plist" --timestamp=none "$app_path"
echo "built $app_path ($bundle_identifier)"

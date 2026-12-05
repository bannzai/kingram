# 引数なしの make は、人が手元の iOS Simulator で触るための入口 (検査・テストは CI が行う)。
# agent はこの Makefile のビルド・起動の target を手元で実行せず、AGENTS.md「検証方法」の外部マシンで確かめる。
.DEFAULT_GOAL := ios

XCODEPROJ := Kingram.xcodeproj
SCHEME := Kingram
CONFIGURATION := Debug
BUNDLE_ID := app.bannzai.kingram
# システムの DerivedData を汚さず、成果物のパスを決め打ちできるようにリポジトリ内に置く。
DERIVED_DATA := tmp/DerivedData
SIMULATOR_APP := $(DERIVED_DATA)/Build/Products/$(CONFIGURATION)-iphonesimulator/Kingram.app
DEVICE_APP := $(DERIVED_DATA)/Build/Products/$(CONFIGURATION)-iphoneos/Kingram.app
SIMULATOR_UDID ?= $(shell SCRIPT_QUIET=1 sim-boot | sed -n 's/^DEVICE_UDID=//p' | tail -n 1)
# 実機ビルドの署名に使う開発チーム。public リポジトリに識別子を置かないため、fastlane と同じ環境変数から受け取る。
DEVELOPMENT_TEAM ?= $(FASTLANE_TEAM_ID)

# build-ios と test は同じ DerivedData を使うため、-j 指定でも並列に起動させない。
.NOTPARALLEL:

.PHONY: build-ios ios device install-device test clean

# Simulator 向けの署名の指定。その場の署名 (CODE_SIGN_IDENTITY=-) で entitlements を埋め、アプリと Widget が
# 共有する保存の場所 (App Group) を Simulator でも取れるようにする。署名しないビルドでは App Group の場所が取れず、
# Widget が記録を読めない (2026-12-05 に CI で実測。 https://github.com/bannzai/kingram/issues/25 )
SIMULATOR_SIGNING := CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=

# Simulator 向けビルド。generic destination のため simulator を起動せずにビルドできる。
build-ios:
	xcodebuild -project $(XCODEPROJ) -scheme $(SCHEME) -configuration $(CONFIGURATION) -derivedDataPath $(DERIVED_DATA) \
		-destination 'generic/platform=iOS Simulator' $(SIMULATOR_SIGNING) build

# sim-boot で起動したプロジェクト固有の iOS Simulator にインストールして起動する。
ios: build-ios
	@set -e; \
	simulator_udid="$(SIMULATOR_UDID)"; \
	[ -n "$$simulator_udid" ] || { echo "Error: sim-boot で Simulator を解決できません (SIMULATOR_UDID=<UDID> を指定してください)" >&2; exit 1; }; \
	xcrun simctl install "$$simulator_udid" $(SIMULATOR_APP); \
	xcrun simctl launch "$$simulator_udid" $(BUNDLE_ID)

# 実機向けビルド。provisioning profile の自動生成とデバイス登録を CLI から行う。
device:
	@[ -n "$(DEVELOPMENT_TEAM)" ] || { echo "Error: 開発チームが分かりません (FASTLANE_TEAM_ID を export するか DEVELOPMENT_TEAM=<チーム ID> を指定してください)" >&2; exit 1; }
	xcodebuild -project $(XCODEPROJ) -scheme $(SCHEME) -configuration $(CONFIGURATION) -derivedDataPath $(DERIVED_DATA) \
		-destination 'generic/platform=iOS' -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
		DEVELOPMENT_TEAM=$(DEVELOPMENT_TEAM) build

# 実機ビルドを iPhone にインストールして起動する。インストール先は DEVICE (名前 / UDID) が優先で、
# 無ければ scripts/select-physical-device.jq が選ぶ。
install-device: device
	@set -e; \
	mkdir -p tmp; \
	device="$(DEVICE)"; \
	if [ -z "$$device" ]; then \
		xcrun devicectl list devices --json-output tmp/devices.json > /dev/null; \
		device=$$(jq -r -f scripts/select-physical-device.jq tmp/devices.json); \
	fi; \
	[ -n "$$device" ] || { echo "Error: インストール先の実機を 1 台に決められません (DEVICE=<名前|UDID> を指定してください)" >&2; exit 1; }; \
	xcrun devicectl device install app --device "$$device" "$(DEVICE_APP)"; \
	xcrun devicectl device process launch --device "$$device" $(BUNDLE_ID)

test:
	@set -e; \
	simulator_udid="$(SIMULATOR_UDID)"; \
	[ -n "$$simulator_udid" ] || { echo "Error: sim-boot で Simulator を解決できません (SIMULATOR_UDID=<UDID> を指定してください)" >&2; exit 1; }; \
	xcodebuild -project $(XCODEPROJ) -scheme $(SCHEME) -derivedDataPath $(DERIVED_DATA) \
		-destination "platform=iOS Simulator,id=$$simulator_udid" $(SIMULATOR_SIGNING) test

clean:
	rm -rf $(DERIVED_DATA)

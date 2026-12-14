# TestFlight への配布

`.github/workflows/ios-deploy.yml` が、Release のビルドを TestFlight (App Store Connect) に上げる。作り方の決まりは castle の ios-deploy-actions skill に従う。

## 起動

- main へのマージ (push) で自動で起動する。手動で起動するのは、配布し直す時 (次のコマンド) と、App Store に出すビルドを作る時 (下の `app-store` のコマンド)

  ```sh
  RUN_URL="$(gh workflow run ios-deploy.yml --ref main | tail -1)"
  gh run watch "$(basename "$RUN_URL")"
  ```

- 入力の `distribution` で、配るビルドの種類を選ぶ。main への push は `testflight-internal` で配る
  - `testflight-internal` (既定): 開発者メニューの入ったビルド。TestFlight の内部テストだけに配れ、外部テストと App Store には出せない
  - `app-store`: 開発者メニューの入っていないビルド。App Store に出すビルドは、審査に出す前にこちらで作り直す

  ```sh
  RUN_URL="$(gh workflow run ios-deploy.yml --ref main -f distribution=app-store | tail -1)"
  gh run watch "$(basename "$RUN_URL")"
  ```

- どちらの種類も、archive の後に開発者メニューが入っているか・いないかを `scripts/check-developer-menu-in-app.sh` で確かめ、想定と違えば上げない
- 配布用の environment `ios-deploy` は main だけが使える。ほかのブランチを `--ref` に指定した run は始まらない
- 配布は同時に 1 本だけで、先の run が終わっていないと最初の step (Reject concurrent dispatch) で失敗する
- main へのマージが続いて後の run がこの形で失敗した時は、後のコミットは TestFlight に上がっていない。先の run が終わってから、main への push と同じ `testflight-internal` の起動 (最初のコマンド。`distribution` を付けない) で手動で起動し直す

## ビルド番号と、失敗した run のやり直し

ビルド番号の決め方と、失敗した run を Re-run してよい条件は、workflow の `BUILD_NUMBER_OFFSET` のコメントが正。

## 署名

- 手動署名。`project.pbxproj` の Release・実機向けの `PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]` と、workflow の ExportOptions の `provisioningProfiles` の profile 名を一致させる
- profile を発行し直す時は、アプリ本体と Widget の 2 枚をまとめて発行し直し、environment の secret (`IOS_PROVISIONING_PROFILE_BASE64`・`IOS_WIDGET_PROVISIONING_PROFILE_BASE64`) を両方更新する。片方だけだと次の archive が失敗する
- App ID の Capability (App Attest・App Group・Private Cloud Compute・HealthKit) を変えた時も、2 枚を発行し直す。Private Cloud Compute は App Store Connect API では有効にできず、`fastlane spaceauth` のセッションで有効にする (castle の ios-deploy-actions skill の `scripts/app-id-capabilities.sh`)
- チーム ID はリポジトリに書かず、environment の secret `APPLE_TEAM_ID` から読む

## Firebase の設定ファイル

`GoogleService-Info.plist` は workflow が environment の secret `GOOGLE_SERVICE_INFO_PLIST_BASE64` から戻し、アプリに入ったことを archive の後に確かめる。戻す理由と検査の中身は `scripts/google-service-info-plist.sh` のヘッダーが正。

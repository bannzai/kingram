# TestFlight への配布

`.github/workflows/ios-deploy.yml` が、Release のビルドを TestFlight (App Store Connect) に上げる。作り方の決まりは castle の ios-deploy-actions skill に従う。

## 起動

- main へのマージ (push) で自動で起動する。配布し直す時だけ手動で起動する

  ```sh
  gh workflow run ios-deploy.yml --ref main
  RUN_ID="$(gh run list --workflow ios-deploy.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
  gh run watch "$RUN_ID"
  ```

- 配布用の environment `ios-deploy` は main だけが使える。ほかのブランチを `--ref` に指定した run は始まらない
- 配布は同時に 1 本だけで、先の run が終わっていないと最初の step (Reject concurrent dispatch) で失敗する

## ビルド番号

`github.run_number + BUILD_NUMBER_OFFSET`。offset は 0 (この workflow の前に上げたビルドが無いため)。

## 失敗した run のやり直し

- Upload to TestFlight まで進んで失敗した run は Re-run しない。原因を直して新しく起動する (Re-run はビルド番号が変わらず、上げた番号の再送として拒否される)
- Upload より前の step で失敗した run は Re-run してよい

## 署名

- 手動署名。`project.pbxproj` の Release・実機向けの `PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]` と、workflow の ExportOptions の profile 名を一致させる (`Kingram.AppStore`・`Kingram.KingramWidget.AppStore`)
- profile を発行し直す時は、アプリ本体と Widget の 2 枚をまとめて発行し直し、environment の secret (`IOS_PROVISIONING_PROFILE_BASE64`・`IOS_WIDGET_PROVISIONING_PROFILE_BASE64`) を両方更新する。片方だけだと次の archive が失敗する
- App ID の Capability (App Attest・App Group `group.app.bannzai.kingram`) を変えた時も、2 枚を発行し直す
- チーム ID はリポジトリに書かず、environment の secret `APPLE_TEAM_ID` から読む

## Firebase の設定ファイル

`GoogleService-Info.plist` はリポジトリに入れていない (`documents/adr/0003-firebase-server-for-ai.md`)。workflow が environment の secret `GOOGLE_SERVICE_INFO_PLIST_BASE64` から戻し、アプリに入ったことを archive の後に確かめる。入っていないビルドは、サーバーの機能 (写真の解析・AI の投稿・フォロー) が出ないため配らない。

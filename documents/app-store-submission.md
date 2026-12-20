# App Store の審査に出す素材と入れ方

審査に出す版の素材 (説明文・スクリーンショット・URL・App Privacy の回答・年齢区分) の正はリポジトリに置き、App Store Connect へはコマンドで入れる。審査への提出は owner が App Store Connect の画面で行う。

## 置き場

| 素材 | 置き場 | App Store Connect へ入れるコマンド |
| --- | --- | --- |
| 名前・サブタイトル・説明文・キーワード・プロモーション用テキスト・各 URL・カテゴリ・著作権 | `fastlane/metadata/` | `fastlane metadata_upload` (`fastlane/Fastfile`) |
| スクリーンショット (6.9 インチの iPhone) | `fastlane/screenshots/ja/` | 同上 |
| App Privacy の回答 | `fastlane/app_privacy_details.json` | castle の appstore-app-privacy skill の `privacy_apply.sh --app-identifier app.bannzai.kingram --json-path fastlane/app_privacy_details.json` |
| 年齢区分の回答 | `fastlane/age_rating_declaration.json` | App Store Connect API の `PATCH /v1/ageRatingDeclarations/<app info の ID>` に、このファイルを `attributes` にして送る |
| プライバシーポリシー・利用規約・紹介ページ (サポートの連絡先) | `docs/` | main へのマージで GitHub Pages (main の `/docs`) が公開する。URL は https://bannzai.github.io/kingram/ |

値段 (無料)・配信する国 (日本だけ)・第三者のコンテンツの回答は、`documents/DIRECTION.md`「決めたこと」の 2026-12-18 の行のとおり App Store Connect に入れてある。

## スクリーンショットの撮り直し

`KingramUITests/AppStoreScreenshotTests.swift` が見本の記録を入れて 5 つのタブを撮る。`.github/workflows/ci.yml` の `build-and-test` が 6.9 インチの iPhone 18 Pro Max で動かし、画像を artifact `screenshots` の `appstore/` に入れる。

```sh
gh workflow run ci.yml --ref <ブランチ>
gh run download <run ID> -n screenshots -D tmp/screenshots
```

取り出した画像を `fastlane/screenshots/ja/` に `01_record.png` のような番号付きの名前で置き、`fastlane metadata_upload` で送る。

紹介ページ (`docs/index.html`) も同じ 5 枚を使う。GitHub Pages が公開するのは main の `docs/` の下だけのため (`gh api repos/bannzai/kingram/pages` の `source` が `main` の `/docs`。2026-12-21 に確認)、撮り直した時は次で `docs/images/` にも写す。

```sh
for n in 1 2 3 4 5; do cp fastlane/screenshots/ja/0${n}_*.png docs/images/screenshot-0${n}.png; done
```

## 認証

App Store Connect API key を環境変数 `ASC_API_KEY_ID`・`ASC_API_KEY_ISSUER_ID`・`ASC_API_KEY_P8_BASE64` で渡す。App Privacy の回答だけは API key で書けないため、Apple ID の fastlane のセッションを使う (castle の appstore-app-privacy skill)。

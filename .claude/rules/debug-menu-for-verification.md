# 調整値の変更と検証用の状態の作り込みは開発者メニューで行う

作りながら調整する数 (`documents/DIRECTION.md` の「調整値」) の変更と、動作確認で到達しにくい状態 (1 週間分の記録がある状態・うんちの後に菌が旅立った状態・投稿が多い状態等) の作り込みは、アプリ内の開発者メニューに操作を足して行う。外部マシンの Simulator (AGENTS.md「検証方法」) で 1 週間分の記録を手で入れると時間がかかるため。

## ルール

- 開発者メニューの導線と操作は、コンパイル条件 `DEVELOPER_MENU` のあるビルド (DEBUG ビルドと TestFlight の内部テスト用のビルド) だけで有効にし、App Store で配るビルドに入れない。`#if DEBUG` ではなく `#if DEVELOPER_MENU` で囲む。UI テスト用の差し替え・起動引数は今までどおり `#if DEBUG` にする (TestFlight の版に出すと決めたのは開発者メニューだけのため。owner の発言は https://github.com/bannzai/kingram/issues/102 、守りの形は `documents/DIRECTION.md`「決めたこと」の 2026-12-13 の行)
- 調整値は、開発者メニューで変えた値がアプリを作り直さずに全画面に反映されるようにする。既定値に戻す操作を置く
- 新しい調整値を足した時は、同じ変更で開発者メニューから変えられるようにする
- 操作要素には `accessibilityIdentifier` (`developer_menu_` で始める) を付ける (リモート simulator の操作ツールと UI テストからの検出用)
- 操作は冪等にする (見本の記録を何回入れても 1 組。再実行してもデータが壊れない)
- 起動引数・環境変数で状態を作る方式は、開発者メニューで置き換えられない時 (アプリの起動完了前に効かせる設定等) だけにする (`~/.claude/rules/debug-menu-first-for-hard-to-reach-states.md`)
- 実装パターンは debug-function skill を参照する

# SwiftData (端末内の保存データ) の決まり

保存データの形は公開後に変えにくい。形の正は `Kingram/Models/` の `@Model` の型で、新しい型を足す時は `~/.claude/documents/rules/show-new-data-structure-to-owner.md` に従う (新しい型の定義は owner に見せる。既存の型へのプロパティの追加は見せない)。`documents/design/data-structure-2026-12-05/index.html` は、作る中身の確認 ( https://github.com/bannzai/kingram/issues/1 ) で owner に見せ、owner の返答 (2026-12-05) を反映したページで、最初の実装はこの形にする。返答の後に agent が足した部分は、`documents/DIRECTION.md` の「決めたこと」で決めた人が agent の行に当たり、owner が直した時はその行が正。

- `@Model` の型は `Kingram/Models/` に 1 型 1 ファイルで置く。画面や処理の都合で詰め替えた型を作らず、`@Model` の型をそのまま画面に渡す
- 保存するのは、利用者が入れた記録 (食べたもの・活動・うんち・実感) だけにする。食物繊維の量・集めた菌の数のように、記録・同梱のデータ・調整値から求められるものは保存せず、読む時に求める。腸内SNS の投稿も SwiftData に保存しない (agent の決定) (`documents/DIRECTION.md`「決めたこと」の 2026-12-05 の行)。その日にモデルが作った投稿は、端末の caches のファイル 1 つに置くだけにする (`Kingram/GutPost/DailyGutPostSource.swift`)
- どの `@Model` の型も `typealias ID = UUID` と `var id: ID` を持つ (owner の決定)。型の別名を作らない決まり (`~/.claude/rules/no-alias-names.md`) の例外で、owner がこの形を指定した
- 日時のプロパティは `〜DateTime`、日だけを指すプロパティは `〜Date` と名付ける。`〜At` は使わない (owner の決定)
- 歩いた記録は `WalkRecord` に持つ。利用者が足す活動の種類は `CustomActivityKind` に、その種類の記録は種類を `kindID` で指す `CustomActivityRecord` に持つ。最初は「活動は種類ごとに型を分ける」(owner の決定) だったが、owner が利用者に種類を自由に足させると決めた ( https://github.com/bannzai/kingram/issues/89 ) ため、歩いた記録を除いてこの形に置き換えた (`documents/DIRECTION.md`「決めたこと」の 2026-12-12 の行)
- 食材などの同梱のデータは `@Model` にせず、読むだけの struct にする。記録からは ID で参照し、値を写さない。その時点の値を残す時だけ、記録に Optional のプロパティで写しを持つ (owner の決定)
- 同梱のデータの struct の ID は `<種類>:<番号や名前の体系>:<体系の中の番号や名前>` の文字列にする (例: `food:mext-8-2023:06084`)。保存した記録が参照するため、一度配った ID とこの作り方は変えない。表示名や並び順から ID を作らない
- 公開前は、型を変えた時に保存データを作り直してよい (移行のコードを書かない)。App Store か TestFlight に出した後に型を変える時は、`VersionedSchema` と `SchemaMigrationPlan` で移行を書き、前の版の保存データを新しい版で開けることをテストで確かめる (版と移行の手順は `Kingram/Recording/RecordStore.swift`。TestFlight のビルド 1.0 (2) の形を `RecordSchemaV1` にした)
- `ModelContainer` はアプリの入口で 1 つだけ作る。テストと Preview は `isStoredInMemoryOnly: true` の container を使い、端末の保存データに触れない
- 保存データを CloudKit で同期しない。投稿を作るモデル (App Store で配るビルドは Apple の Private Cloud Compute) へ送るのは owner が決めた記録の一部 (食べたものの名前と量・歩いた分数・うんちがあったことと旅立った菌の数) だけで、うんちの形と実感は送らない。自分のサーバーへは、腸を公開している時に、モデルが作った投稿の本文を送り、利用者が「フォローした人にうんちを知らせる」を入れた時だけうんちの知らせ (旅立った菌の数) を、「うんちの形も知らせる」も入れた時だけうんちの形を送る (owner の決定。issue #154)。実感はどこにも送らない (`documents/adr/0003-firebase-server-for-ai.md`・`documents/adr/0004-private-cloud-compute-for-app-store-build.md`)

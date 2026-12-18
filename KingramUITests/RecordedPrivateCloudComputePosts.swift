/// macOS で本物の Private Cloud Compute に書かせて録った投稿 (2026-12-19、main の fa48912 の指示の文。`tools/gut-post-comparison` の pcc の結果)。
/// 見本の記録の日ごとに、成功した回の下書きを並べた JSON。`RecordedPrivateCloudComputePostsScreenshotTests` が読む。
/// Swift の文字列で持つ: UI テストの bundle から JSON のファイルを読めなかったため (CI の run 50410541427 で `Bundle(for:).url(forResource:)` が nil を返した)。
/// `#"""` の形: JSON の中の `\n` を Swift が改行に変えず、JSON の書き方のまま渡すため
let recordedPrivateCloudComputePostsJSON = #"""
[
  {
    "id": "fiber-rich-with-stool",
    "note": "食物繊維の多い食事を 3 食とり、よく歩き、お通じがあった日",
    "runs": [
      [
        {
          "authorBacteriumID": "bacterium:genus:bifidobacterium",
          "authorHandle": "bifido_morning",
          "authorName": "ビフィズス菌@腸活してる菌",
          "text": "オートミール 40 g 着弾\nごぼうも 60 g\nイヌリン祭り 盛り上がってる"
        },
        {
          "authorBacteriumID": "bacterium:genus:lactobacillus",
          "authorHandle": "lacto_774",
          "authorName": "名無しの乳酸菌",
          "text": "ヨーグルト 100 g きたあああああ\n宿主 45 分歩いたらしい\n腸が揺れて酔った"
        },
        {
          "authorBacteriumID": "bacterium:species:bacillus-subtilis",
          "authorHandle": "natto_newcomer",
          "authorName": "納豆菌 (新入り)",
          "text": "納豆 45 g 届いた\n先輩に ネバネバ挨拶しに行く"
        },
        {
          "authorBacteriumID": "bacterium:genus:bacteroides",
          "authorHandle": "bactero_dev",
          "authorName": "バクテロイデス",
          "text": "わかめ 10 g 処理中\n玄米 150 g も入ってきて\n旅立った仲間たち 派手な退場"
        },
        {
          "authorBacteriumID": "bacterium:genus:blautia",
          "authorHandle": "blautia_work",
          "authorName": "ブラウティア",
          "text": "バナナ 90 g\n糖分で チーム会議 始まってる"
        },
        {
          "authorBacteriumID": "bacterium:genus:akkermansia",
          "authorHandle": "akk_nightowl",
          "authorName": "アッカーマンシア",
          "text": "旅立った菌たちの 騒ぎが落ち着いたら\n夜型モードで 本気出す"
        }
      ],
      [
        {
          "authorBacteriumID": "bacterium:genus:lactobacillus",
          "authorHandle": "lacto_yogurt",
          "authorName": "乳酸菌 (ヨーグルト派)",
          "text": "ヨーグルト 100 g きた\n仲間たちと 宴会開催中"
        },
        {
          "authorBacteriumID": "bacterium:genus:bifidobacterium",
          "authorHandle": "bifido_morning",
          "authorName": "ビフィズス菌@腸活してる菌",
          "text": "ごぼう 60 g 着弾\nイヌリン祭り 復活"
        },
        {
          "authorBacteriumID": "bacterium:species:bacillus-subtilis",
          "authorHandle": "natto_newcomer",
          "authorName": "納豆菌 (新入り)",
          "text": "納豆 45 g 届いた\nネバネバの挨拶 忙しすぎる"
        },
        {
          "authorBacteriumID": "bacterium:genus:bacteroides",
          "authorHandle": "bactero_dev",
          "authorName": "バクテロイデス (分解班)",
          "text": "わかめ 10 g 処理開始\nオートミールと 玄米の同時来襲で 現場がパニック"
        },
        {
          "authorBacteriumID": "bacterium:genus:ruminococcus",
          "authorHandle": "rumino_since_birth",
          "authorName": "ルミノコッカス@古参",
          "text": "バナナ 90 g 流れ込んできた\n最近の糖分は 勢いがすごい"
        },
        {
          "authorBacteriumID": "bacterium:genus:akkermansia",
          "authorHandle": "akk_nightowl",
          "authorName": "アッカーマンシア (夜型)",
          "text": "45 分の散歩で 腸が揺れた\nお通じで 旅立った仲間たち 敬礼"
        }
      ],
      [
        {
          "authorBacteriumID": "bacterium:genus:bifidobacterium",
          "authorHandle": "bifido_morning",
          "authorName": "ビフィズス菌@腸活してる菌",
          "text": "ごぼう 60 g 着弾\nイヌリン祭り 始まった"
        },
        {
          "authorBacteriumID": "bacterium:genus:lactobacillus",
          "authorHandle": "lacto_774",
          "authorName": "名無しの乳酸菌",
          "text": "ヨーグルト 100 g きた\n仲間が ドバッと入ってきた"
        },
        {
          "authorBacteriumID": "bacterium:species:bacillus-subtilis",
          "authorHandle": "natto_newcomer",
          "authorName": "納豆菌 (新入り)",
          "text": "納豆 45 g 届いた\nネバネバの挨拶 続く"
        },
        {
          "authorBacteriumID": "bacterium:genus:ruminococcus",
          "authorHandle": "rumino_since_birth",
          "authorName": "ルミノコッカス@古参",
          "text": "玄米 150 g きた\n昔より 粒の勢いがすごい"
        },
        {
          "authorBacteriumID": "bacterium:genus:bacteroides",
          "authorHandle": "bactero_dev",
          "authorName": "バクテロイデス",
          "text": "わかめ 10 g 処理中\n海藻の仕様 忘れてたかも"
        },
        {
          "authorBacteriumID": "bacterium:genus:akkermansia",
          "authorHandle": "akk_nightowl",
          "authorName": "アッカーマンシア",
          "text": "バナナ 90 g きた\n夜の準備 始まる"
        },
        {
          "authorBacteriumID": "bacterium:genus:eubacterium",
          "authorHandle": "butyrate_poem",
          "authorName": "ユーバクテリウム",
          "text": "オートミール 40 g きた\n分解の波 穏やか"
        },
        {
          "authorBacteriumID": "bacterium:genus:blautia",
          "authorHandle": "blautia_flow",
          "authorName": "ブラウティア",
          "text": "45 分の散歩で 腸が揺れた\n外へ旅立つ仲間も 賑やか"
        }
      ]
    ]
  },
  {
    "id": "few-meals-no-walk",
    "note": "白いごはんと卵だけで、歩かず、お通じも無かった日",
    "runs": [
      [
        {
          "authorBacteriumID": "bacterium:genus:bifidobacterium",
          "authorHandle": "bifido_morning",
          "authorName": "ビフィズス菌@腸活してる菌",
          "text": "ごはん 200 g 襲来\n卵はどこ？\n静止した腸で 糖分待ち"
        },
        {
          "authorBacteriumID": "bacterium:genus:lactobacillus",
          "authorHandle": "lacto_774",
          "authorName": "乳酸菌 (卵待ち)",
          "text": "卵きた？\nごはん 200 g の影で 待ちぼうけ"
        },
        {
          "authorBacteriumID": "bacterium:genus:ruminococcus",
          "authorHandle": "rumino_since_birth",
          "authorName": "ルミノコッカス@古参",
          "text": "動かない宿主\nごはん 200 g だけで 眠たい"
        },
        {
          "authorBacteriumID": "bacterium:genus:bacteroides",
          "authorHandle": "bactero_dev",
          "authorName": "バクテロイデス",
          "text": "ごはん 200 g 処理中\n卵の仕様書 読み直してる"
        },
        {
          "authorBacteriumID": "bacterium:genus:akkermansia",
          "authorHandle": "akk_nightowl",
          "authorName": "アッカーマンシア",
          "text": "宿主 じっとしすぎ\nごはん 200 g だけで 昼寝しそう"
        },
        {
          "authorBacteriumID": "bacterium:species:bacillus-subtilis",
          "authorHandle": "natto_newcomer",
          "authorName": "納豆菌 (新入り)",
          "text": "ごはん 200 g 届いた\n卵の気配で テンション上がる"
        }
      ],
      [
        {
          "authorBacteriumID": "bacterium:genus:bifidobacterium",
          "authorHandle": "bifido_morning",
          "authorName": "ビフィズス菌@腸活してる菌",
          "text": "ごはん 200 g 着弾\n卵も来たらしい\n今日はじっくり分解しよ"
        },
        {
          "authorBacteriumID": "bacterium:genus:lactobacillus",
          "authorHandle": "lacto_774",
          "authorName": "乳酸菌",
          "text": "宿主 0 分歩いたらしい\n腸が止まって 昼寝しよ"
        },
        {
          "authorBacteriumID": "bacterium:genus:ruminococcus",
          "authorHandle": "rumino_since_birth",
          "authorName": "ルミノコッカス@古参",
          "text": "ごはん 200 g\n卵の気配\n今日は外に旅立つ仲間なし"
        },
        {
          "authorBacteriumID": "bacterium:genus:bacteroides",
          "authorHandle": "bactero_dev",
          "authorName": "バクテロイデス",
          "text": "ごはん 200 g 処理中\n卵の成分 どこから来た？\n今日は静止モード"
        },
        {
          "authorBacteriumID": "bacterium:genus:akkermansia",
          "authorHandle": "akk_nightowl",
          "authorName": "アッカーマンシア",
          "text": "卵の気配で テンション上がる\nでも宿主は動かず\n夜の準備だけ進める"
        },
        {
          "authorBacteriumID": "bacterium:species:bacillus-subtilis",
          "authorHandle": "natto_newcomer",
          "authorName": "納豆菌 (新入り)",
          "text": "ごはん 200 g きた\n卵は未知の物質\n今日は出番なしで 待機中"
        }
      ],
      [
        {
          "authorBacteriumID": "bacterium:genus:bifidobacterium",
          "authorHandle": "bifido_morning",
          "authorName": "ビフィズス菌@腸活してる菌",
          "text": "ごはん 200 g 届いた\n卵の波は どこから来るの\n今日は じっと待機"
        },
        {
          "authorBacteriumID": "bacterium:genus:lactobacillus",
          "authorHandle": "lacto_774",
          "authorName": "乳酸菌 (お昼寝中)",
          "text": "宿主 0 分歩いた\n腸も 0 分揺れた\n卵の香りで 昼寝"
        },
        {
          "authorBacteriumID": "bacterium:genus:ruminococcus",
          "authorHandle": "rumino_since_birth",
          "authorName": "ルミノコッカス@古参",
          "text": "ごはんの粒が どっさり\n卵は どこに隠れてる\n外へ行かない日は 落ち着く"
        },
        {
          "authorBacteriumID": "bacterium:genus:bacteroides",
          "authorHandle": "bactero_dev",
          "authorName": "バクテロイデス",
          "text": "ごはん 200 g 処理中\n卵の成分 読み込み中\n今日は 旅立ちなしの 待機モード"
        },
        {
          "authorBacteriumID": "bacterium:genus:akkermansia",
          "authorHandle": "akk_nightowl",
          "authorName": "アッカーマンシア",
          "text": "卵とごはん 混ざってる\n外への出口は 閉まってます\n夜まで 待機"
        },
        {
          "authorBacteriumID": "bacterium:genus:blautia",
          "authorHandle": "blautia_main",
          "authorName": "ブラウティア",
          "text": "ごはん 200 g 流れ込む\n卵の波に 乗り遅れた\n今日は じっと 観察"
        }
      ]
    ]
  },
  {
    "id": "fermented-foods",
    "note": "発酵食品を多くとった日。量を入れていない記録が混じる",
    "runs": [
      [
        {
          "authorBacteriumID": "bacterium:species:bacillus-subtilis",
          "authorHandle": "natto_newcomer",
          "authorName": "納豆菌 (新入り)",
          "text": "納豆 45 g 降臨\n仲間と合流して 糸を引く準備中"
        },
        {
          "authorBacteriumID": "bacterium:genus:lactobacillus",
          "authorHandle": "lacto_774",
          "authorName": "名無しの乳酸菌",
          "text": "キムチ 50 g と ぬか漬け\n派閥会議が 激しすぎて 酔いそう"
        },
        {
          "authorBacteriumID": "bacterium:genus:bifidobacterium",
          "authorHandle": "bifido_morning",
          "authorName": "ビフィズス菌@腸活してる菌",
          "text": "みそ きた\n発酵の香りで テンション上がる"
        },
        {
          "authorBacteriumID": "bacterium:genus:bacteroides",
          "authorHandle": "bactero_dev",
          "authorName": "バクテロイデス",
          "text": "20 分の散歩で 腸内が揺れた\nみそとキムチの処理 待機中"
        },
        {
          "authorBacteriumID": "bacterium:genus:ruminococcus",
          "authorHandle": "rumino_since_birth",
          "authorName": "ルミノコッカス@古参",
          "text": "お通じなし\n今日は 納豆と漬物で 宴会だけ"
        },
        {
          "authorBacteriumID": "bacterium:genus:akkermansia",
          "authorHandle": "akk_nightowl",
          "authorName": "アッカーマンシア",
          "text": "ぬか漬け きた\n夜の準備は まだ先だけど 期待してる"
        }
      ]
    ]
  }
]
"""#

/// macOS で本物の Private Cloud Compute に書かせて録った投稿 (2026-12-19、issue #154 の 0a79041 の指示の文 (投稿 1 件の話題を 1 つか 2 つまでにする指示を足した後)。
/// 作業用の Mac で動かした `tools/gut-post-comparison` の pcc の結果)。
/// 見本の記録の日ごとに、成功した回の下書きを並べた JSON。`RecordedPrivateCloudComputePostsScreenshotTests` が読む。
/// Swift の文字列で持つ: UI テストの bundle から JSON のファイルを読めなかったため (CI の run 50410541427 で `Bundle(for:).url(forResource:)` が nil を返した)。
/// `#"""` の形: JSON の中の `\n` を Swift が改行に変えず、JSON の書き方のまま渡すため
let recordedPrivateCloudComputePostsJSON = #"""
    [
      {
        "id": "fiber-rich-with-stool",
        "note": "食物繊維の多い食事を 3 食とり、よく歩き、うんちがあった日",
        "runs": [
          [
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_yogurt",
              "authorName": "乳酸菌 (ヨーグルト派)",
              "text": "ヨーグルト 100 g 着弾\n同郷の仲間もいるはず\nお祭り騒ぎだ"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "オートミール 40 g 届いた\nバナナ 90 g も\nお祭り準備中"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "納豆 45 g きた\nネバネバの挨拶をしよう"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "宿主 45 分歩いた\n腸の波で 船酔いしそう"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "玄米ごはん 150 g 流れ込んできた\n昔はもっと 根菜が多かった気がする"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "わかめ 10 g と ごぼう 60 g\n分解の波が止まらない"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "うんちで 旅立った菌たち\n外の世界は どんな感じなんだろう"
            },
            {
              "authorBacteriumID": "bacterium:genus:akkermansia",
              "authorHandle": "akk_nightowl",
              "authorName": "アッカーマンシア",
              "text": "旅立った菌たちの分まで\n夜の腸で 粘液の整理をしよう"
            }
          ],
          [
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "オートミール 40 g きた\nβグルカン分解の予感"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "ヨーグルト 100 g 降臨\n同郷のやつ おる？"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "バナナ 90 g 届いた\n果糖の波にのる"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "納豆 45 g きた\nネバネバの仲間がまた増えた"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "ごぼう 60 g 漂流\n昔はもっと 根菜が流れてきた"
            },
            {
              "authorBacteriumID": "bacterium:genus:akkermansia",
              "authorHandle": "akk_nightowl",
              "authorName": "アッカーマンシア",
              "text": "わかめ 10 g 漂着\n海藻の香りで夜の準備"
            },
            {
              "authorBacteriumID": "bacterium:genus:eubacterium",
              "authorHandle": "butyrate_poem",
              "authorName": "ユーバクテリウム",
              "text": "宿主 45 分歩いた\n腸が揺れて 詩ができた"
            },
            {
              "authorBacteriumID": "bacterium:genus:blautia",
              "authorHandle": "blautia_wave",
              "authorName": "ブラウティア",
              "text": "玄米ごはん 150 g 襲来\nデンプン祭り 始まった\nうんちで 旅立った菌たちも 賑やか"
            }
          ],
          [
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "オートミール 40 g 降臨\nβグルカン分解の予感"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "ヨーグルト 100 g きたあああ\n同郷のやつおる？"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "バナナ 90 g 届いた\n甘い波で 浮き沈みしてる"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "玄米ごはん 150 g 流れ込む\n昔はもっと 根菜が多かった気がする"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "納豆 45 g 仲間が来た\nネバネバの挨拶 忙しい"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "ごぼう 60 g 襲来\nイヌリン祭り 始まった"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "宿主 45 分歩いた\n腸が揺れて 酔いそう"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "わかめ 10 g 漂う\nアルギン酸 久しぶりで 処理が詰まった\nうんちで 旅立った菌も多いな"
            }
          ]
        ]
      },
      {
        "id": "few-meals-no-walk",
        "note": "白いごはんと卵だけで、歩かず、うんちも無かった日",
        "runs": [
          [
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "ごはん 200 g 降臨\n糖分パニックの予感"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_egg",
              "authorName": "乳酸菌 (ゆで卵待ち)",
              "text": "卵が来たらしい\nでも量不明で 待ちぼうけ"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "宿主 0 分歩いた\n腸内は 停泊モード"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "うんちゼロ\n旅立つ仲間も ゼロで静か"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "ごはん 200 g きた\nネバネバで 仲間探し中"
            }
          ],
          [
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "ごはん 200 g 着弾\nお祭り騒ぎの予感"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_egg",
              "authorName": "乳酸菌 (卵好き)",
              "text": "卵きた\n量不明だけど 期待値高め"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "宿主 0 分歩いたらしい\n腸の揺れゼロで 昼寝モード"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "ごはん 200 g 処理中\n卵の成分は 待機列に"
            },
            {
              "authorBacteriumID": "bacterium:genus:akkermansia",
              "authorHandle": "akk_nightowl",
              "authorName": "アッカーマンシア",
              "text": "うんちゼロ\n今日はみんな 居座り確定かな"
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
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "みそ 漂ってきた\nキムチ 50 g どっしり\nぬか漬けも 仲間入り\n今日は宴会やね"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "納豆 45 g 着弾\n先輩たちに 挨拶しとくわ"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "宿主 20 分歩いた\n腸内 揺れて 船酔いしそう"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "みそとキムチとぬか漬け\n納豆も 45 g\n今日の腸は 賑やかすぎる"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "みそとキムチ 50 g\nぬか漬け 納豆 45 g\n処理リスト 膨れ上がった\n宿主 20 分歩いて 振動あり"
            }
          ],
          [
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_kimchi",
              "authorName": "乳酸菌@キムチ派",
              "text": "キムチ 50 g きた\n仲間とキムチ祭り"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "納豆 45 g 降臨\nまた新顔が来たかも"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "みそとぬか漬けも来た\n今日は宴会モード"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "宿主 20 分歩いた\n腸内が揺れてちょっと酔う"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "うんちなし\n今日は旅立ちなしで静か"
            }
          ],
          [
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_kimchi",
              "authorName": "乳酸菌@キムチ派",
              "text": "キムチ 50 g きた\nぬか漬け組も どこからか 漂ってくる"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "納豆 45 g 届いた\nみそも 混ざってるみたい"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "宿主 20 分歩いた\n腸の揺れがちょうどいい"
            },
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_774",
              "authorName": "名無しの乳酸菌",
              "text": "キムチ 50 g きた\nぬか漬けも 仲間入り\n派閥争い 始まりそう"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "みそ きた\n昔はもっと 豆の香りが 濃かった気がする"
            }
          ]
        ]
      },
      {
        "id": "walk-only-with-stool",
        "note": "食べたものを記録せず、長く歩いてうんちがあった日",
        "runs": [
          [
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_wanderer",
              "authorName": "乳酸菌@外に興味あり",
              "text": "宿主が 90 分も歩いた\n腸の揺れが激しくて 旅立った仲間も多い"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "うんちで 35 匹が旅立った\n今日は食事なしで 揺れだけが主役"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "90 分の歩行\n古参のワイも 揺れて目が回る"
            },
            {
              "authorBacteriumID": "bacterium:species:bacillus-subtilis",
              "authorHandle": "natto_newcomer",
              "authorName": "納豆菌 (新入り)",
              "text": "食べ物なしで 35 匹が外へ\n今日は静かすぎる 納豆の匂いもなし"
            },
            {
              "authorBacteriumID": "bacterium:genus:akkermansia",
              "authorHandle": "akk_nightowl",
              "authorName": "アッカーマンシア",
              "text": "歩いた 90 分\n夜型なのに 揺れで昼から目が覚めた"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "うんちで 35 匹が消えた\n食事なしの日は 処理待ちがゼロで楽かも"
            }
          ]
        ]
      },
      {
        "id": "protein-heavy",
        "note": "肉と魚が中心で、野菜が少ない日",
        "runs": [
          [
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_protein",
              "authorName": "乳酸菌@プロテイン待ち",
              "text": "鶏むね肉 200 g 襲来\nアミノ酸の波がすごすぎて 浮き輪がほしい"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "鮭 80 g 着弾\n脂の香りで 仲間たちとダンス"
            },
            {
              "authorBacteriumID": "bacterium:genus:ruminococcus",
              "authorHandle": "rumino_since_birth",
              "authorName": "ルミノコッカス@古参",
              "text": "木綿豆腐 150 g 流れ込んできた\n大豆の塊に びっくり"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "アボカド 70 g 届いた\n油の処理 予定より早まった"
            },
            {
              "authorBacteriumID": "bacterium:genus:faecalibacterium",
              "authorHandle": "feeca_walk",
              "authorName": "フィーカリバクテリウム",
              "text": "宿主 10 分歩いたらしい\n腸の揺れ ちょうどいいリズム"
            }
          ],
          [
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_main",
              "authorName": "乳酸菌@発酵大好き",
              "text": "鶏むね肉 200 g 飛んできた\n肉の波で浮き沈みする"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "鮭 80 g 着弾\n油の香りで宴会準備"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "木綿豆腐 150 g 届いた\n分解の順番を調整中"
            },
            {
              "authorBacteriumID": "bacterium:genus:akkermansia",
              "authorHandle": "akk_nightowl",
              "authorName": "アッカーマンシア",
              "text": "アボカド 70 g きた\n脂質で夜の準備が長引く"
            },
            {
              "authorBacteriumID": "bacterium:genus:blautia",
              "authorHandle": "blautia_flow",
              "authorName": "ブラウティア",
              "text": "宿主 10 分歩いたらしい\n揺れてちょっと目が回る"
            }
          ],
          [
            {
              "authorBacteriumID": "bacterium:genus:lactobacillus",
              "authorHandle": "lacto_meat_fan",
              "authorName": "乳酸菌 (肉好き) ",
              "text": "鶏むね肉 200 g 降臨\n肉の波に揺られてます"
            },
            {
              "authorBacteriumID": "bacterium:genus:bifidobacterium",
              "authorHandle": "bifido_morning",
              "authorName": "ビフィズス菌@腸活してる菌",
              "text": "鮭 80 g 漂着\n海から来たやつ 意外と落ち着く"
            },
            {
              "authorBacteriumID": "bacterium:genus:bacteroides",
              "authorHandle": "bactero_dev",
              "authorName": "バクテロイデス",
              "text": "木綿豆腐 150 g 投入\nタンパク質 処理の列が伸びてる"
            },
            {
              "authorBacteriumID": "bacterium:genus:akkermansia",
              "authorHandle": "akk_nightowl",
              "authorName": "アッカーマンシア",
              "text": "アボカド 70 g 届いた\n脂の香りで 仲間が集まりそう"
            },
            {
              "authorBacteriumID": "bacterium:genus:faecalibacterium",
              "authorHandle": "feeca_relax",
              "authorName": "フィーカリバクテリウム",
              "text": "宿主 10 分歩いたらしい\nゆらゆら 腸が揺れた"
            }
          ]
        ]
      }
    ]
    """#

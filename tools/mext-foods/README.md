# 成分表から食材を作る

`generate_foods.py` は、日本食品標準成分表 (八訂) 増補 2023 年の Excel から、同梱のデータ `Kingram/Resources/Master.json` の食材を作る (issue https://github.com/bannzai/kingram/issues/122 )。食材を 1 品ずつ手で書かない。

```sh
python3 tools/mext-foods/generate_foods.py          # Master.json と excluded-foods.tsv を書き直す
python3 tools/mext-foods/generate_foods.py --check  # 書き直した結果が今のファイルと違えば exit 1
python3 -m unittest discover -s tools/mext-foods/test
```

Python 3.10 以上の標準ライブラリだけで動く。CI (`.github/workflows/ci.yml` の `script-tests`) がテストを動かし、テストが `Master.json` と `excluded-foods.tsv` が成分表から作った結果と同じことを確かめる。

## 元のファイル

`source/` に、文部科学省の案内のページ ( https://www.mext.go.jp/a_menu/syokuhinseibun/mext_00001.html 、更新日 2026 年 3 月 27 日の版) の次の 2 つを、名前だけ変えて置いている。ページの URL が版ごとに変わり、取り直すと CI が不安定になるため、リポジトリに入れた。

| ファイル | 元の URL |
| --- | --- |
| `standard-tables-2023-chapter2.xlsx` | https://www.mext.go.jp/content/20260327-mxt_kagsei-mext-000029402_02.xlsx (第 2 章 日本食品標準成分表) |
| `carbohydrate-tables-2023-fiber.xlsx` | https://www.mext.go.jp/content/20260327-mxt_kagsei-mext-000029402_14.xlsx (炭水化物成分表編 別表1 食物繊維成分表) |

利用条件: 文部科学省の Q&A ( https://www.mext.go.jp/content/20230428-mxt_kagsei-index_020.pdf の 1-11) は、書籍やアプリ等で成分表を使う時の許諾の手続きは要らないとし、出典名として「八訂成分表」を明示するよう求めている。

新しい版が出た時は、2 つのファイルを置き換えて `generate_foods.py` を実行する。一度配った食材の ID (`food:mext-8-2023:<食品番号>`) は保存した記録が参照するため、版が変わっても今の ID を消さない扱いを、その時に決める。

## 入れる食品

- 第 2 章の表の食品のうち、調理済み流通食品類 (18 群。料理) でなく、食物繊維総量 (`FIB-`) が 0 より多い数のもの。括弧付きの推計値も数として入れる
- 食物繊維総量が `Tr` (最小記載量の 0.1 g に達しない) の食品は、量の計算に使う数が無いため入れず、`excluded-foods.tsv` に理由と並べる。`-` (未測定) と 0 の食品は、食物繊維を含むと書かれていないため入れない
- `Master.json` の `isCommon` が true の食材 (ふだん食べる物として 1 品ずつ選んで入れた 68 品目) は先頭に残す。同じ食品番号の食品は作らない。名前・量・目安・手で書いた線は残し、難消化でんぷん・不溶性食物繊維・水溶性食物繊維の線と食物繊維の種類ごとの量を下の決まりで後ろに足して、線があれば育菌の印を付ける (手で書いた線と前から引いていた線は決まりに当たらなくても消さない。その線は `documents/connection-sources.json` に出典を書く。補菌の食材には足さない。issue #123)

## 食材の値

- 名前: 成分表の食品名から先頭の大分類 (＜魚類＞ 等) を外し、全角の空白を半角にしたもの。中分類 (（かんきつ類）・［パン類］) は「パン」などの検索に当たるように残す
- 食物繊維の量: 第 2 章の表の「食物繊維総量」
- 栄養素への線 (`documents/DIRECTION.md` の 2026-12-13 の行): 食物繊維成分表の値から、難消化性でん粉が食物繊維総量の 1 割以上なら「難消化でんぷん」、不溶性が水溶性以上で 0 より多いなら「不溶性食物繊維」、水溶性が水溶性と不溶性の和の 3 割以上で 0 より多いなら「水溶性食物繊維」 (2026-12-16 の行)。食材には水溶性・不溶性・難消化性でん粉の量 (`solubleFiberGramsPer100g`・`insolubleFiberGramsPer100g`・`resistantStarchGramsPer100g`) も入れる (値の無い種類は入れない。難消化性でん粉は AOAC.2011.25 法の不溶性の内数)。水溶性と不溶性は AOAC.2011.25 法 (水溶性は低分子量と高分子量の和) の値があればそれを、無ければプロスキー変法の値を使う (本表の食物繊維総量は AOAC.2011.25 法の値がある食品ではその値のため、内訳と総量の測り方をそろえる)。`Tr` は 0 とみなす。片方の量しか無い食品 (乾燥わかめ・まこんぶ等) は、無い方の種類の線を引かず、有る方の線は無い方を食物繊維総量から有る方を引いた量と置いても当たる時だけ引く。成分表に列の無いイヌリン・グルコマンナン等の線は引かない (1 品ずつ選んだ食材には、成分を測った資料で確かめて手で書く。`documents/connection-sources.json`)
- 線が 1 つも引けない食品 (水溶性・不溶性がどちらも 0 か Tr の食品・食物繊維総量しか無い食品・片方の量が少なく上の決まりに当たらない食品) は線を作らずに入れ、育菌の印 (`role`) を付けない。記録はできるが菌は集まらない

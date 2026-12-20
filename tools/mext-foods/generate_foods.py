#!/usr/bin/env python3
"""日本食品標準成分表 (八訂) 増補 2023 年の Excel から、同梱のデータ (Kingram/Resources/Master.json) の食材を作る。

使い方 (リポジトリの直下から):
    python3 tools/mext-foods/generate_foods.py          # Master.json と excluded-foods.tsv を書き直す
    python3 tools/mext-foods/generate_foods.py --check  # 書き直した結果が今のファイルと違えば exit 1

Master.json の食材のうち `isCommon` が true のもの (1 品ずつ選んで入れた食材) は、手で書いた線を残したまま成分表の値から決める線
(水溶性食物繊維・不溶性食物繊維・難消化でんぷん) と食物繊維の種類ごとの量を足し、育菌の印を付け直して残す (補菌の食材は成分表の線を外す)。ほかの食材は作り直す。
成分表が調理の状態・皮の有無・産地などで分けている同じ食材の食品は、1 つの食材にまとめる (merged_foods)。
成分表から作る食材にも、出典の一覧 (documents/connection-sources.json) に書いた手の線を引く。食材を選ぶ画面に出す食材は、表 (picker-foods.tsv) で選んだものだけにする (`isPickable`)。
食材以外の段 (栄養素・菌・代謝物・作用) は読んだまま書き戻す。何回実行しても同じファイルになる。
入れる食品と栄養素への線の決まりは tools/mext-foods/README.md。Python の標準ライブラリだけで動く。
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import zipfile
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from decimal import Decimal
from pathlib import Path

TOOL_DIRECTORY = Path(__file__).resolve().parent
REPOSITORY_ROOT = TOOL_DIRECTORY.parent.parent
MASTER_PATH = REPOSITORY_ROOT / "Kingram" / "Resources" / "Master.json"
EXCLUDED_PATH = TOOL_DIRECTORY / "excluded-foods.tsv"
MERGED_NAMES_PATH = TOOL_DIRECTORY / "merged-food-names.tsv"
PICKER_FOODS_PATH = TOOL_DIRECTORY / "picker-foods.tsv"
CONNECTION_SOURCES_PATH = REPOSITORY_ROOT / "documents" / "connection-sources.json"
STANDARD_TABLE_PATH = TOOL_DIRECTORY / "source" / "standard-tables-2023-chapter2.xlsx"
FIBER_TABLE_PATH = TOOL_DIRECTORY / "source" / "carbohydrate-tables-2023-fiber.xlsx"

FOOD_ID_PREFIX = "food:mext-8-2023:"
INSOLUBLE_FIBER_ID = "nutrient:kingram:insoluble-fiber"
RESISTANT_STARCH_ID = "nutrient:kingram:resistant-starch"
SOLUBLE_FIBER_ID = "nutrient:kingram:soluble-fiber"
# 成分表の値から決める線の先。ほかの栄養素への線は 1 品ずつ選んだ食材に手で書く
TABLE_LINK_IDS = (RESISTANT_STARCH_ID, INSOLUBLE_FIBER_ID, SOLUBLE_FIBER_ID)
# 調理済み流通食品類。料理は入れない (issue #122)
PREPARED_FOODS_GROUP = "18"
# 難消化性でん粉の線を引く、食物繊維総量に占める割合の下限 (documents/DIRECTION.md の 2026-12-13 の行)
RESISTANT_STARCH_MIN_SHARE = Decimal("0.1")
# 水溶性と不溶性の和に占める水溶性の割合の下限。成分表の食品の約 3 分の 2 は水溶性が 3 割に届かないため、
# 3 割にすると水溶性の線の有る食材と無い食材に分かれ、食材ごとに光る道筋が変わる (2026-12-16 に Master.json の食材 1,297 品で数えた。documents/DIRECTION.md の 2026-12-16 の行)
SOLUBLE_FIBER_MIN_SHARE = Decimal("0.3")

# 成分表の食品名の語のうち、同じ食材の中の違い (調理の状態・皮の有無・保存の仕方・栽培や産地・品種の色・等級・味付けや中身のあん) を表すもの。
# 名前からこの語を外して同じになる食品は 1 つの食材にまとめる (owner の指示。documents/DIRECTION.md の 2026-12-20 の行)。
# 語は 2026-12-20 に、Master.json の成分表から作った食材 1,293 品の名前の語を数えて選んだ
STATE_WORDS = frozenset(
    """生 ゆで 乾 油いため 皮なし 皮つき 冷凍 水煮 いり 焼き 蒸し フライ 天ぷら 素揚げ 電子レンジ調理 ソテー 揚げ 水戻し 塩抜き 油抜き 湯戻し 水さらし 乾燥
    カット 常法洗浄 次亜塩素酸洗浄 夏採り 冬採り 通年平均 菌床栽培 原木栽培 土耕栽培 水耕栽培 養殖 株採り 鉄釜 ステンレス釜 素干し 塩蔵 湯通し塩蔵 蒸し干し
    国産 輸入 米国産 中国産 ブラジル産 1等 2等 普通 早生 大粒種 小粒種 白肉種 黄肉種 赤肉種 緑肉種 紅肉種 白色種 黄色種 緑色種 酸味種 甘味種 うるち米 精白粒 玄穀
    味付け 無塩 高糖度 低糖度 こしあん入り つぶしあん入り こしあん つぶしあん こしあん・つぶしあん混合 関東風 関西風 缶詰 水煮缶詰 水煮びん詰
    ストレートジュース 濃縮還元ジュース （ネクター） 食塩無添加 食塩添加 通常タイプ 濃縮タイプ 塩分無調整タイプ 塩分調整タイプ レギュラータイプ リッチタイプ リーンタイプ 一般用 学校給食用強化品
    （生を揚げたもの） （市販冷凍食品を揚げたもの） 調理後全体 調理後のめん （添付調味料等を含むもの） （添付調味料等を含まないもの） （スープを残したもの）
    （凝固剤：塩化マグネシウム） （凝固剤：硫酸カルシウム） （沸騰水で短時間加熱したもの） じょうのう 砂じょう 軟白""".split()
)
# 成分表の食品名の語のうち、食べる部位を表すもの。部位が 1 つしか無い食材は名前から外し (めキャベツ 結球葉 → めキャベツ)、
# 部位が 2 つ以上ある食材 (だいこんの根と葉) は別の食材のままにする
PART_WORDS = frozenset(
    "果実 根 葉 茎葉 塊根 塊茎 球茎 結球葉 りん茎 若ざや 花序 根茎 若茎 葉柄 若芽 未熟種子 全粒 花らい 未熟豆 芽ばえ 茎 花茎 りん茎葉 胞子茎 花びら 根・茎葉 花らい・茎 葉･果実 果肉 全果".split()
)
# 部位が 2 つ以上ある食材で、部位を付けない名前で呼ぶ方の部位 (だいこん = 根、かぶ = 根)。ふだんその名前で指す部位を選んだ
MAIN_PART_WORDS = frozenset("果実 根 塊根 塊茎 球茎 結球葉 りん茎 花序 全粒 根茎 若茎 茎葉".split())
# 成分表の食品名の先頭に付く原料の名前。後ろに製品の名前が続く時は外す (こむぎ ［パン類］ ロールパン → ロールパン)
MATERIAL_PREFIX_WORDS = frozenset("こむぎ こめ だいず おおむぎ とうもろこし そば えんばく ライむぎ".split())

SPREADSHEET_NAMESPACE = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
RELATIONSHIP_NAMESPACE = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"


@dataclass(frozen=True)
class Amount:
    """成分表の 1 つの欄の値。`value` は数 (括弧付きの推計値を含む)。Tr は `is_trace`、"-" (未測定) と空欄は両方 None/False。"""

    # 欄の数。Tr・未測定・空欄は None
    value: Decimal | None
    # 欄が Tr (最小記載量に達しない) か
    is_trace: bool = False

    @property
    def comparable(self) -> Decimal | None:
        """大小を比べる時の値。Tr (最小記載量に達しない) は 0 とみなす"""
        return Decimal(0) if self.is_trace else self.value


def parse_amount(text: str) -> Amount:
    """成分表の欄の文字を読む。"5.7"・"(1.3)" (推計値)・"14.0†" (注の印) は数、"Tr"・"(Tr)" は痕跡、"-"・空欄・"*" は値なし"""
    stripped = text.strip().rstrip("†")
    if stripped in ("Tr", "(Tr)"):
        return Amount(value=None, is_trace=True)
    match = re.fullmatch(r"\(?(\d+(?:\.\d+)?(?:E[+-]?\d+)?)\)?", stripped)
    if match is None:
        return Amount(value=None)
    # Excel の値は 1.1000000000000001 のような 2 進数の誤差を含むため、成分表の最小の桁より十分細かい 6 桁で丸める
    return Amount(value=Decimal(f"{float(match.group(1)):.6f}").normalize())


def column_index(reference: str) -> int:
    """"B12" のような欄の位置から、0 始まりの列の番号を返す"""
    number = 0
    for letter in re.match(r"[A-Z]+", reference).group(0):
        number = number * 26 + ord(letter) - ord("A") + 1
    return number - 1


def rich_text(element: ET.Element | None) -> str:
    """文字列の要素 (共有文字列の `si`・インライン文字列の `is`) の表示の文字を返す。直下の `t` と書式付きの区間 `r` の `t` だけを順に読み、
    ふりがな (`rPh`) は読まない (食品番号 17118 の「低カロリータイプ」に、ふりがなの「カラダ」が付いているため)"""
    if element is None:
        return ""
    parts = []
    for child in element:
        if child.tag == f"{{{SPREADSHEET_NAMESPACE}}}t":
            parts.append(child.text or "")
        elif child.tag == f"{{{SPREADSHEET_NAMESPACE}}}r":
            parts.extend(text.text or "" for text in child.findall(f"{{{SPREADSHEET_NAMESPACE}}}t"))
    return "".join(parts)


def read_first_sheet_rows(path: Path) -> list[list[str]]:
    """xlsx の最初のシート (成分表の「表全体」) の行を、欄の文字の並びで返す"""
    with zipfile.ZipFile(path) as archive:
        shared_strings = []
        if "xl/sharedStrings.xml" in archive.namelist():
            for item in ET.fromstring(archive.read("xl/sharedStrings.xml")).findall(f"{{{SPREADSHEET_NAMESPACE}}}si"):
                shared_strings.append(rich_text(item))
        target = {
            relationship.get("Id"): relationship.get("Target")
            for relationship in ET.fromstring(archive.read("xl/_rels/workbook.xml.rels"))
        }[
            ET.fromstring(archive.read("xl/workbook.xml"))
            .find(f"{{{SPREADSHEET_NAMESPACE}}}sheets")[0]
            .get(f"{{{RELATIONSHIP_NAMESPACE}}}id")
        ].lstrip("/")
        sheet = ET.fromstring(archive.read(target if target.startswith("xl/") else f"xl/{target}"))
    rows = []
    for row in sheet.iter(f"{{{SPREADSHEET_NAMESPACE}}}row"):
        cells: dict[int, str] = {}
        for cell in row.findall(f"{{{SPREADSHEET_NAMESPACE}}}c"):
            value = cell.find(f"{{{SPREADSHEET_NAMESPACE}}}v")
            kind = cell.get("t")
            if kind == "s":
                text = shared_strings[int(value.text)] if value is not None else ""
            elif kind == "inlineStr":
                text = rich_text(cell.find(f"{{{SPREADSHEET_NAMESPACE}}}is"))
            else:
                text = value.text if value is not None else ""
            cells[column_index(cell.get("r"))] = text
        if cells:
            rows.append([cells.get(index, "") for index in range(max(cells) + 1)])
    return rows


def food_rows_by_identifier(rows: list[list[str]], identifiers: list[str]) -> list[dict[str, str]]:
    """成分識別子 (例: "FIB-") が書かれた見出しの行から欄の位置を見つけ、食品の行ごとに 群・番号・名前・指定した成分識別子の欄の文字を返す"""
    positions = {identifier: next(row for row in rows if identifier in row).index(identifier) for identifier in identifiers}
    foods = []
    for row in rows:
        if len(row) > 3 and re.fullmatch(r"\d{5}", row[1]):
            food = {"group": row[0], "number": row[1], "name": row[3]}
            for identifier, position in positions.items():
                food[identifier] = row[position] if position < len(row) else ""
            foods.append(food)
    return foods


def display_name(source_name: str) -> str:
    """成分表の食品名を画面に出す名前にする。先頭の大分類 (＜魚類＞ 等) を外し、全角の空白を半角にする。
    中分類 (（かんきつ類）・［パン類］) は「パン」などの検索に当たるように残す"""
    name = re.sub(r"^＜[^＞]*＞　", "", source_name)
    return re.sub(r"[　 ]+", " ", name).strip()


def rule_name(source_name: str) -> tuple[str, tuple[str, ...]]:
    """成分表の食品名 `source_name` から、同じ食材をまとめる決まりで作った名前と、食べる部位の語の並びを返す。
    名前は、大分類・先頭の中分類 (（だいこん類）)・角括弧の中分類 (［パン類］)・同じ食材の中の違いの語 (STATE_WORDS)・果汁の割合・部位の語・
    繰り返しの語・製品の名前の前の原料の名前 (MATERIAL_PREFIX_WORDS) を外したもの"""
    words: list[str] = []
    for word in re.sub(r"^（[^）]*）|［[^］]*］", "", display_name(source_name)).split():
        if word not in STATE_WORDS and not re.fullmatch(r"\d+%果汁入り飲料", word) and word not in words:
            words.append(word)
    names = [word for word in words if word not in PART_WORDS]
    return (
        " ".join(names[1:] if len(names) > 1 and names[0] in MATERIAL_PREFIX_WORDS else names),
        tuple(word for word in words if word in PART_WORDS),
    )


def read_name_rules(path: Path) -> list[tuple[str, str]]:
    """まとめた食材の名前の表 (merged-food-names.tsv) を、(食品番号か rule_name の名前の正規表現, まとめた食材の名前) の並びで返す。1 行目は見出し"""
    return [tuple(line.split("\t")) for line in path.read_text(encoding="utf-8").splitlines()[1:] if line]


def read_picker_foods(path: Path) -> dict[str, str]:
    """食材を選ぶ画面に出す食材の表 (picker-foods.tsv) を、食品番号から食材の名前への対応で返す。1 行目は見出しで、列は 食品番号・食材の名前・ふだん食べる理由。
    理由が空の行・同じ食品番号が 2 回ある行があれば ValueError (選んだ理由を食材ごとに残す決まりのため。issue #169)"""
    picker: dict[str, str] = {}
    for line in [line for line in path.read_text(encoding="utf-8").splitlines()[1:] if line]:
        number, name, reason = line.split("\t")
        if not reason.strip():
            raise ValueError(f"食材を選ぶ画面に出す理由が無い: {number} {name}")
        if number in picker:
            raise ValueError(f"食材を選ぶ画面に出す食材が 2 回書かれている: {number}")
        picker[number] = name
    return picker


def hand_links_by_food(sources: dict) -> dict[str, list[str]]:
    """出典の一覧 `sources` (documents/connection-sources.json の中身) の、食材から栄養素への菌が増える方向の線を、食材の ID から先の ID の並び (一覧の順) への対応で返す。
    食材からの菌が増える方向の線の先が栄養素でない時は ValueError (食材の `nutrientIDs` に菌の ID を入れないため)"""
    links: dict[str, list[str]] = {}
    for link in sources["links"]:
        if link["from"].startswith(FOOD_ID_PREFIX) and link.get("direction") != "decrease":
            if not link["to"].startswith("nutrient:"):
                raise ValueError(f"食材から栄養素でないものへの菌が増える方向の線: {link['from']} → {link['to']}")
            links.setdefault(link["from"], []).append(link["to"])
    return links


def with_picker_marks(foods: list[dict], picker: dict[str, str], source_names: dict[str, str]) -> list[dict]:
    """まとめた食材 `foods` (merged_foods の結果) の全てに、食材を選ぶ画面に出すか (`isPickable`) を付けて返す。出すのは表 `picker` の食品番号の食材。
    出す食材のうち成分表の食品名 (`source_names`) を持つものには、その食材と、まとめた食品の成分表の名前 (display_name) のうち食材の名前と違うものを、
    検索に当てる名前 (`searchNames`) として付ける (まとめた名前「小麦粉」を「薄力粉」で探せるようにするため。issue #169)。
    表の食品番号の食材が無い時と、表の名前が食材の名前と違う時は ValueError (選んだ食材を取り違えないため)"""
    mismatched = [f"{number} {name}" for number, name in picker.items() if f"{FOOD_ID_PREFIX}{number}" not in {food["id"] for food in foods if food["name"] == name}]
    if mismatched:
        raise ValueError(f"食材を選ぶ画面に出す表の食品番号と名前が、食材と合わない: {mismatched}")
    marked = []
    for food in foods:
        is_pickable = food["id"].removeprefix(FOOD_ID_PREFIX) in picker
        search_names = list(
            dict.fromkeys(
                display_name(source_names[number])
                for number in [food_id.removeprefix(FOOD_ID_PREFIX) for food_id in [food["id"], *food.get("mergedFoodIDs", [])]]
                if number in source_names and display_name(source_names[number]) != food["name"]
            )
        )
        marked.append({**food, "isPickable": is_pickable, **({"searchNames": search_names} if is_pickable and search_names else {})})
    return marked


def table_name(number: str, name: str, name_rules: list[tuple[str, str]]) -> str | None:
    """食品番号 `number`・決まりで作った名前 `name` の食品に、表 `name_rules` が付ける名前を返す。当たる行が無ければ None。
    食品番号の行を正規表現の行より先に見て、正規表現は名前の全体に当て、上の行を先に使う。名前の `\\1` は正規表現の括弧の中身に置き換える"""
    for target, merged in name_rules:
        if target == number:
            return merged
    for target, merged in name_rules:
        if not re.fullmatch(r"\d{5}", target) and (match := re.fullmatch(target, name)):
            return match.expand(merged)
    return None


def merged_foods(common_foods: list[dict], foods: list[dict], source_names: dict[str, str], name_rules: list[tuple[str, str]]) -> list[dict]:
    """1 品ずつ選んだ食材 `common_foods` と成分表から作った食材 `foods` (generated_foods の結果) を、同じ食材ごとに 1 つにまとめて返す。
    `source_names` は食品番号から成分表の食品名への対応。まとめる先の名前は、表 `name_rules` が付ける名前、無ければ決まりで作った名前 (rule_name) で、
    同じ名前で部位が違う食品は、ふだんその名前で指す部位 (1 品ずつ選んだ食材の部位、無ければ MAIN_PART_WORDS を含む部位、無ければ先の部位) だけを名前のままにし、ほかは名前の後ろに部位を付ける。
    1 品ずつ選んだ食材は名前・値・線を変えず、同じ名前になった成分表の食品をまとめる先になる (その食材の成分表の食品名から決まりで作った名前と同じ食品も、その食材にまとめる)。
    ほかは、名前ごとに食べる時の状態の食品 (eaten_state_words の語を名前に持つ食品。無ければ食品番号の最も小さい食品) の値と線を残して名前を付け直す。まとめた食品の ID は、残した食材の `mergedFoodIDs` に食品番号の順で入れる
    (前の版が別の食材として配った ID で、保存した記録が指すため消さない)。1 品ずつ選んだ食材を先に、ほかは残した食品の食品番号の順に返す"""
    common_names = {food["name"] for food in common_foods}
    common_name_by_rule_name: dict[tuple[str, tuple[str, ...]], str] = {}
    for food in common_foods:
        if (source_name := source_names.get(food["id"].removeprefix(FOOD_ID_PREFIX))) is not None:
            if common_name_by_rule_name.setdefault(rule_name(source_name), food["name"]) != food["name"]:
                raise ValueError(f"1 品ずつ選んだ食材の成分表の名前が、決まりで同じ名前になる: {food['name']}・{common_name_by_rule_name[rule_name(source_name)]}")
    named: list[tuple[str | None, tuple[str, tuple[str, ...]], dict]] = []
    for food in foods:
        number = food["id"].removeprefix(FOOD_ID_PREFIX)
        key = rule_name(source_names[number])
        named.append((table_name(number, key[0], name_rules) or common_name_by_rule_name.get(key), key, food))
    parts_by_rule_name: dict[str, list[tuple[str, ...]]] = {}
    for key in list(common_name_by_rule_name) + [key for name, key, _ in named if name is None]:
        if key[1] not in parts_by_rule_name.setdefault(key[0], []):
            parts_by_rule_name[key[0]].append(key[1])

    def name_with_parts(key: tuple[str, tuple[str, ...]]) -> str:
        """表にも 1 品ずつ選んだ食材にも当たらない食品の名前を返す。同じ名前で部位が違う食品がある時、ふだんその名前で指す部位でなければ後ろに部位を付ける"""
        parts = parts_by_rule_name[key[0]]
        return (
            key[0]
            if key[1]
            == next(
                (part for part in parts if (key[0], part) in common_name_by_rule_name),
                next((part for part in parts if MAIN_PART_WORDS.intersection(part)), parts[0]),
            )
            else " ".join([key[0], *key[1]])
        )

    members_by_name: dict[str, list[dict]] = {}
    for name, key, food in named:
        members_by_name.setdefault(name if name is not None else name_with_parts(key), []).append(food)
    merged = [
        {**food, **({"mergedFoodIDs": [member["id"] for member in members_by_name[food["name"]]]} if food["name"] in members_by_name else {})}
        for food in common_foods
    ]
    representatives = []
    for name, members in members_by_name.items():
        if name in common_names:
            continue
        representative = next(
            (
                food
                for words in eaten_state_words(members[0]["id"].removeprefix(FOOD_ID_PREFIX))
                for food in members
                if words.intersection(re.split(r"[ ［］]", display_name(source_names[food["id"].removeprefix(FOOD_ID_PREFIX)])))
            ),
            members[0],
        )
        representatives.append(
            {
                **representative,
                "name": name,
                **({"mergedFoodIDs": [food["id"] for food in members if food is not representative]} if len(members) > 1 else {}),
            }
        )
    return merged + sorted(representatives, key=lambda food: food["id"])


def eaten_state_words(number: str) -> list[frozenset[str]]:
    """食品番号 `number` の食品をまとめた食材で、値と線を残す食品を選ぶ時に探す語を、先に探す順で返す。食べる時の状態の食品を残すためのもので、
    穀類 (01) と豆類 (04) は炊いた・ゆでた状態を 生 (生めん・乾いた豆) より先に、ほかは 生 を先に、無ければゆでた・戻した状態を探す
    (乾いた状態は 100 g あたりの食物繊維の量がゆでた状態の数倍から十数倍になり、食べた重さで記録すると多く数えるため)"""
    cooked = [frozenset({"水稲めし", "ゆで"}), frozenset({"調理後全体", "水煮", "水戻し"})]
    return [*cooked, frozenset({"生"})] if number[:2] in ("01", "04") else [frozenset({"生"}), *cooked]


def soluble_and_insoluble(fiber_row: dict[str, str]) -> tuple[Decimal | None, Decimal | None]:
    """食物繊維成分表の 1 行 `fiber_row` から、可食部 100 g あたりの水溶性と不溶性の食物繊維の量 (g) を返す。Tr は 0。
    プロスキー変法の 2 つの欄に値があればそれを、無ければ AOAC.2011.25 法 (水溶性は低分子量と高分子量の和) の 3 つの欄を使う。
    どちらの法でも欄が欠ける時は両方 None を返す。成分表は海藻の行で欄が欠ける理由を「高分子量水溶性食物繊維と不溶性食物繊維は分別していない」
    と備考に書いており、片方の欄の数は 2 つの種類を合わせた量のため"""
    soluble = parse_amount(fiber_row["FIBSOL"]).comparable
    insoluble = parse_amount(fiber_row["FIBINS"]).comparable
    if soluble is not None and insoluble is not None:
        return soluble, insoluble
    low, high, aoac_insoluble = (parse_amount(fiber_row[column]).comparable for column in ("FIB-SDFS", "FIB-SDFP", "FIB-IDF"))
    if low is None or high is None or aoac_insoluble is None:
        return None, None
    return low + high, aoac_insoluble


def fiber_type_grams(fiber_row: dict[str, str] | None) -> dict[str, float]:
    """食材に持たせる、可食部 100 g あたりの食物繊維の種類ごとの量 (g) を、Master.json の鍵の名前と値の組で返す。
    値の無い種類の鍵は入れない (成分表の食物繊維の表に無い食品は空)"""
    if fiber_row is None:
        return {}
    soluble, insoluble = soluble_and_insoluble(fiber_row)
    return {
        key: float(value)
        for key, value in [
            ("solubleFiberGramsPer100g", soluble),
            ("insolubleFiberGramsPer100g", insoluble),
            ("resistantStarchGramsPer100g", parse_amount(fiber_row["STARES"]).comparable),
        ]
        if value is not None
    }


def nutrient_ids(fiber_row: dict[str, str] | None, total_fiber: Decimal) -> list[str]:
    """食物繊維成分表の値から、確かめられる栄養素への線を返す (documents/DIRECTION.md の 2026-12-13 と 2026-12-16 の行)。
    難消化でんぷん: 難消化性でん粉が食物繊維総量の 1 割以上。不溶性食物繊維: 不溶性が水溶性以上で、不溶性が 0 より多い。
    水溶性食物繊維: 水溶性が水溶性と不溶性の和の 3 割以上で、0 より多い。水溶性と不溶性の量は soluble_and_insoluble で、
    分けて測った量が無い食品 (乾燥わかめ等) にはどちらの線も引かない"""
    if fiber_row is None:
        return []
    links = []
    resistant_starch = parse_amount(fiber_row["STARES"]).value
    if resistant_starch is not None and resistant_starch >= total_fiber * RESISTANT_STARCH_MIN_SHARE:
        links.append(RESISTANT_STARCH_ID)
    soluble, insoluble = soluble_and_insoluble(fiber_row)
    if soluble is None or insoluble is None:
        return links
    if insoluble > 0 and insoluble >= soluble:
        links.append(INSOLUBLE_FIBER_ID)
    if soluble > 0 and soluble >= (soluble + insoluble) * SOLUBLE_FIBER_MIN_SHARE:
        links.append(SOLUBLE_FIBER_ID)
    return links


def common_food_with_table_links(food: dict, standard_row: dict[str, str] | None, fiber_row: dict[str, str] | None) -> dict:
    """1 品ずつ選んで入れた食材 `food` に、成分表から作る食材と同じ決まり (nutrient_ids) の線と、食物繊維の種類ごとの量 (fiber_type_grams) を足したものを返す。
    手で書いた線 (イヌリン等。出典は documents/connection-sources.json) は前に残す。決まりに当たらない難消化でんぷん・水溶性食物繊維・不溶性食物繊維の線も、
    手で書いたものは消さない (owner の決定。documents/DIRECTION.md の 2026-12-16 の行)。
    補菌の印 ("add") の食材は、成分表の決まりの線を外し、手で書いたほかの線と印をそのまま返す (種類ごとの量は足す)。補菌の食材は食べた量で集まる数が決まり、たどれる菌に等分するため、
    成分表の線を足すと食材に含まれる菌 (納豆菌等) の取り分が減るため。
    それ以外は線があれば育菌の印を付け、無ければ外す (成分表から作る食材と同じ)。
    手で書いた菌が減る方向の線 (`decreasedBacteriumIDs`。出典は documents/connection-sources.json の direction が decrease の線) はそのまま残し、印の決め方には使わない"""
    total = parse_amount(standard_row["FIB-"]).value if standard_row is not None else None
    if food.get("role") == "add":
        links = [link for link in food["nutrientIDs"] if link not in TABLE_LINK_IDS]
        role = "add"
    else:
        links = food["nutrientIDs"] + [
            link for link in (nutrient_ids(fiber_row, total) if total is not None and total > 0 else []) if link not in food["nutrientIDs"]
        ]
        role = "grow" if links else None
    # 鍵の並びは成分表から作る食材と同じ (id・name・fiberGramsPer100g・食物繊維の種類ごとの量・role・nutrientIDs・amountGuide・isCommon)。
    # 菌が減る方向の線は、ほかの段への線 (nutrientIDs) の後ろに置く
    return {
        "id": food["id"],
        "name": food["name"],
        "fiberGramsPer100g": food["fiberGramsPer100g"],
        **fiber_type_grams(fiber_row),
        **({"role": role} if role else {}),
        "nutrientIDs": links,
        **({"decreasedBacteriumIDs": food["decreasedBacteriumIDs"]} if "decreasedBacteriumIDs" in food else {}),
        **({"amountGuide": food["amountGuide"]} if "amountGuide" in food else {}),
        "isCommon": True,
    }


def generated_foods(
    standard_rows: list[dict[str, str]],
    fiber_rows: list[dict[str, str]],
    common_food_numbers: set[str],
    hand_links: dict[str, list[str]],
) -> tuple[list[dict], list[tuple[str, str, str]]]:
    """成分表から作る食材と、食物繊維を含むと書かれているが入れない食品 (番号・成分表の名前・理由) を返す。
    入れるのは、調理済み流通食品類でなく、食物繊維総量が 0 より多い数の食品。1 品ずつ選んで入れた食材と同じ食品番号のものは作らない。
    食材の ID から出典の一覧に書いた線への対応 `hand_links` (hand_links_by_food) の線は、成分表の決まりの線より前に引く (1 品ずつ選んだ食材と同じ並び)。
    どちらも食品番号の順に返す (成分表の掲載の順は食品番号の順と一致しないため)"""
    fiber_by_number = {row["number"]: row for row in fiber_rows}
    foods = []
    excluded = []
    for row in sorted(standard_rows, key=lambda row: row["number"]):
        if row["group"] == PREPARED_FOODS_GROUP or row["number"] in common_food_numbers:
            continue
        total = parse_amount(row["FIB-"])
        if total.is_trace:
            excluded.append((row["number"], row["name"], "食物繊維総量が Tr (最小記載量の 0.1 g に達しない) で、量の計算に使う数が無い"))
            continue
        if total.value is None or total.value <= 0:
            continue
        food_id = f"{FOOD_ID_PREFIX}{row['number']}"
        food_hand_links = hand_links.get(food_id, [])
        links = food_hand_links + [link for link in nutrient_ids(fiber_by_number.get(row["number"]), total.value) if link not in food_hand_links]
        food: dict = {
            "id": food_id,
            "name": display_name(row["name"]),
            "fiberGramsPer100g": float(total.value),
            **fiber_type_grams(fiber_by_number.get(row["number"])),
        }
        # 栄養素への線が無い食材は、菌までたどれないため育菌の印を付けない (同梱のデータの 木綿豆腐 と同じ)
        if links:
            food["role"] = "grow"
        food["nutrientIDs"] = links
        food["isCommon"] = False
        foods.append(food)
    return foods, excluded


def render_master(
    master: dict,
    standard_rows: list[dict[str, str]],
    fiber_rows: list[dict[str, str]],
    name_rules: list[tuple[str, str]],
    sources: dict,
    picker: dict[str, str],
) -> tuple[str, str]:
    """今の Master.json の中身 `master` から、書き直した Master.json と excluded-foods.tsv の文字を返す。成分表から作った食材は、
    出典の一覧 `sources` の手の線を引き (hand_links_by_food)、まとめた食材の名前の表 `name_rules` と決まりで、同じ食材ごとに 1 つにまとめる (merged_foods)。
    食材を選ぶ画面に出す食材の表 `picker` (read_picker_foods) で印を付ける (with_picker_marks)。
    `isCommon` が真偽値でない食材があれば ValueError (欠けた食材を生成し直す食材と取り違えて消さないため)"""
    malformed = [food.get("id") for food in master["foods"] if not isinstance(food.get("isCommon"), bool)]
    if malformed:
        raise ValueError(f"isCommon が true か false でない食材がある: {malformed}")
    standard_by_number = {row["number"]: row for row in standard_rows}
    fiber_by_number = {row["number"]: row for row in fiber_rows}
    common_foods = [
        common_food_with_table_links(
            food, standard_by_number.get(food["id"].removeprefix(FOOD_ID_PREFIX)), fiber_by_number.get(food["id"].removeprefix(FOOD_ID_PREFIX))
        )
        for food in master["foods"]
        if food.get("isCommon") is True
    ]
    common_food_numbers = {food["id"].removeprefix(FOOD_ID_PREFIX) for food in common_foods}
    foods, excluded = generated_foods(standard_rows, fiber_rows, common_food_numbers, hand_links_by_food(sources))
    source_names = {row["number"]: row["name"] for row in standard_rows}
    return (
        json.dumps(
            {
                **master,
                "foods": with_picker_marks(merged_foods(common_foods, foods, source_names, name_rules), picker, source_names),
            },
            ensure_ascii=False,
            indent=2,
        )
        + "\n",
        "\n".join(["食品番号\t成分表の食品名\t入れない理由"] + ["\t".join(item) for item in excluded]) + "\n",
    )


def write_replacing(path: Path, text: str) -> None:
    """`text` を UTF-8・改行 LF で同じディレクトリの一時ファイルに書き終えてから `path` に置き換える。
    Master.json は次の実行の入力でもあるため、書く途中で失敗しても前の中身を残す。失敗した時は一時ファイルを消す
    (一時ファイルはアプリのリソースのフォルダにでき、git の ignore の対象でもないため)"""
    temporary = path.with_name(f".{path.name}.tmp")
    try:
        temporary.write_bytes(text.encode("utf-8"))
        temporary.replace(path)
    except BaseException:
        temporary.unlink(missing_ok=True)
        raise


def main() -> int:
    """成分表から Master.json と除外の一覧を書き直す。--check の時は書き直さず、今のファイルとバイト列で違えば 1 を返す"""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="書き直さず、今のファイルと違えば exit 1")
    arguments = parser.parse_args()

    current_master_bytes = MASTER_PATH.read_bytes()
    standard_rows = food_rows_by_identifier(read_first_sheet_rows(STANDARD_TABLE_PATH), ["FIB-"])
    fiber_rows = food_rows_by_identifier(
        read_first_sheet_rows(FIBER_TABLE_PATH), ["FIBSOL", "FIBINS", "FIB-SDFS", "FIB-SDFP", "FIB-IDF", "STARES"]
    )
    master_text, excluded_text = render_master(
        json.loads(current_master_bytes.decode("utf-8")),
        standard_rows,
        fiber_rows,
        read_name_rules(MERGED_NAMES_PATH),
        json.loads(CONNECTION_SOURCES_PATH.read_text(encoding="utf-8")),
        read_picker_foods(PICKER_FOODS_PATH),
    )

    if arguments.check:
        stale = [str(path.relative_to(REPOSITORY_ROOT)) for path, now, expected in [
            (MASTER_PATH, current_master_bytes, master_text),
            (EXCLUDED_PATH, EXCLUDED_PATH.read_bytes() if EXCLUDED_PATH.exists() else b"", excluded_text),
        ] if now != expected.encode("utf-8")]
        if stale:
            print(f"成分表から作った結果と違う: {', '.join(stale)}。python3 tools/mext-foods/generate_foods.py を実行して書き直す", file=sys.stderr)
            return 1
        return 0
    write_replacing(MASTER_PATH, master_text)
    write_replacing(EXCLUDED_PATH, excluded_text)
    return 0


if __name__ == "__main__":
    sys.exit(main())

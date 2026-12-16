"""Master.json のつながりの線と、線ごとの出典の一覧 documents/connection-sources.json の突き合わせ。
リポジトリの直下から python3 -m unittest discover -s tools/mext-foods/test で動かす。"""

import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import generate_foods  # noqa: E402

REPOSITORY_ROOT = Path(__file__).resolve().parents[3]
MASTER_PATH = REPOSITORY_ROOT / "Kingram" / "Resources" / "Master.json"
SOURCES_PATH = REPOSITORY_ROOT / "documents" / "connection-sources.json"


def master_links(master: dict) -> list[tuple[str, str]]:
    """Master.json の線 (元の ID, 先の ID) を、食材 → 栄養素 → 腸内細菌 → 代謝物 → 健康への作用 の段の順に返す"""
    return [
        (node["id"], target)
        for section, key in [("foods", "nutrientIDs"), ("nutrients", "bacteriumIDs"), ("bacteria", "metaboliteIDs"), ("metabolites", "effectIDs")]
        for node in master[section]
        for target in node[key]
    ]


class ConnectionSourcesTests(unittest.TestCase):
    """どの線にも、開いて確かめた出典がある"""

    @classmethod
    def setUpClass(cls):
        """Master.json と出典の一覧を 1 回だけ読む"""
        cls.master = json.loads(MASTER_PATH.read_text(encoding="utf-8"))
        cls.sources = json.loads(SOURCES_PATH.read_text(encoding="utf-8"))
        total_by_number = {
            row["number"]: generate_foods.parse_amount(row["FIB-"]).value
            for row in generate_foods.food_rows_by_identifier(generate_foods.read_first_sheet_rows(generate_foods.STANDARD_TABLE_PATH), ["FIB-"])
        }
        fiber_by_number = {
            row["number"]: row
            for row in generate_foods.food_rows_by_identifier(
                generate_foods.read_first_sheet_rows(generate_foods.FIBER_TABLE_PATH), ["FIBSOL", "FIBINS", "FIB-SDFS", "FIB-SDFP", "FIB-IDF", "STARES"]
            )
        }
        # 成分表の決まり (nutrient_ids) が引く食材 → 栄養素の線。出典の一覧には書かず、tableRule の出典で確かめる
        cls.table_rule_lines = {
            (food["id"], link)
            for food in cls.master["foods"]
            for number in [food["id"].removeprefix(generate_foods.FOOD_ID_PREFIX)]
            if total_by_number.get(number) is not None and total_by_number[number] > 0
            for link in generate_foods.nutrient_ids(fiber_by_number.get(number), total_by_number[number])
        }

    def test_every_line_has_sources_and_every_sourced_line_is_drawn(self):
        """Master.json の線のうち出典の一覧に無いものが、成分表の値に決まり (nutrient_ids) を当てて引ける食材 → 難消化でんぷん・不溶性食物繊維の線だけで、
        出典の一覧の線がどれも Master.json にあることを確かめる。決まりに当たらないのに手で残した線は、出典の一覧に書く"""
        drawn = set(master_links(self.master))
        sourced = {(link["from"], link["to"]) for link in self.sources["links"]}
        self.assertEqual(sorted(line for line in drawn - sourced if line not in self.table_rule_lines), [], "出典の無い線がある")
        self.assertEqual(sorted(sourced - drawn), [], "Master.json に無い線の出典がある")

    def test_sourced_lines_are_not_duplicated(self):
        """出典の一覧に、同じ (元, 先) の線が 2 回書かれていないことを確かめる。"""
        pairs = [(link["from"], link["to"]) for link in self.sources["links"]]
        self.assertEqual(len(pairs), len(set(pairs)))

    def test_every_source_has_url_title_and_quote(self):
        """出典の 1 件ずつが URL・題・引用を持ち、どの線にも研究の強さを書いた evidence があり、出典の無い線は evidence が「出典なし」で始まることを確かめる。"""
        self.assertEqual([(link["from"], link["to"]) for link in self.sources["links"] if not link.get("evidence", "").strip()], [], "evidence が空の線がある")
        for link in [*self.sources["links"], self.sources["tableRule"]]:
            # 出典が見つからなかった線も owner の決定で残す (documents/DIRECTION.md の 2026-12-16 の行)。その時は理由を evidence に書く
            if not link["sources"]:
                self.assertTrue(link.get("evidence", "").startswith("出典なし"), f"{link.get('from')} → {link.get('to')} に出典が無い")
            for source in link["sources"]:
                with self.subTest(link=f"{link.get('from')} → {link.get('to')}", title=source.get("title")):
                    # Phenol-Explorer (phenol-explorer.eu) は http でだけ配信しているため http も認める
                    self.assertRegex(source.get("url", ""), r"^https?://")
                    self.assertTrue(source.get("title"))
                    self.assertTrue(source.get("quote"))

    def test_every_node_is_reachable_from_some_food(self):
        """栄養素・菌・代謝物・健康への作用のどれもが、いずれかの食材から線をたどって届くことを確かめる。"""
        # どの食材からも届かない要素は、画面に出しても光らないため置かない
        reached = {food["id"] for food in self.master["foods"]}
        for source, target in master_links(self.master):
            if source in reached:
                reached.add(target)
        for section in ["nutrients", "bacteria", "metabolites", "effects"]:
            for node in self.master[section]:
                with self.subTest(id=node["id"]):
                    self.assertIn(node["id"], reached)


if __name__ == "__main__":
    unittest.main()

"""Master.json のつながりの線と、線ごとの出典の一覧 documents/connection-sources.json の突き合わせ。
リポジトリの直下から python3 -m unittest discover -s tools/mext-foods/test で動かす。"""

import json
import unittest
from pathlib import Path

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
        cls.table_nutrient_ids = set(cls.sources["tableRule"]["nutrientIDs"])

    def test_every_line_has_sources_and_every_sourced_line_is_drawn(self):
        """成分表の決まりの線を除く Master.json の線と、出典の一覧の線が過不足なく一致することを確かめる。"""
        # 成分表の決まりで引く線 (食材 → 難消化でんぷん・不溶性食物繊維) を除く全ての線が、出典の一覧と過不足なく一致する
        drawn = {(source, target) for source, target in master_links(self.master) if target not in self.table_nutrient_ids}
        sourced = {(link["from"], link["to"]) for link in self.sources["links"]}
        self.assertEqual(sorted(drawn - sourced), [], "出典の無い線がある")
        self.assertEqual(sorted(sourced - drawn), [], "Master.json に無い線の出典がある")

    def test_sourced_lines_are_not_duplicated(self):
        """出典の一覧に、同じ (元, 先) の線が 2 回書かれていないことを確かめる。"""
        pairs = [(link["from"], link["to"]) for link in self.sources["links"]]
        self.assertEqual(len(pairs), len(set(pairs)))

    def test_table_rule_lines_start_from_foods_only(self):
        """成分表の決まりの栄養素から菌への線は、出典の一覧の線と一致することを確かめる。"""
        # 似ているが出典の一覧で確かめる側: 成分表の決まりの栄養素から菌への線は、決まりでなく出典で確かめる
        for nutrient in self.master["nutrients"]:
            if nutrient["id"] in self.table_nutrient_ids:
                with self.subTest(id=nutrient["id"]):
                    self.assertEqual(
                        sorted({link["to"] for link in self.sources["links"] if link["from"] == nutrient["id"]}),
                        sorted(nutrient["bacteriumIDs"]),
                    )

    def test_every_source_has_url_title_and_quote(self):
        """出典の 1 件ずつが URL・題・引用を持つことを確かめる。"""
        for link in [*self.sources["links"], self.sources["tableRule"]]:
            self.assertTrue(link["sources"], f"{link.get('from')} → {link.get('to')} に出典が無い")
            for source in link["sources"]:
                with self.subTest(link=f"{link.get('from')} → {link.get('to')}", title=source.get("title")):
                    # Phenol-Explorer (phenol-explorer.eu) は http でだけ配信しているため http も認める
                    self.assertRegex(source.get("url", ""), r"^https?://")
                    self.assertTrue(source.get("title"))
                    self.assertTrue(source.get("quote"))

    def test_every_node_is_reachable_from_some_food(self):
        """栄養素・菌・代謝物・健康への作用のどれもが、いずれかの食材から線をたどって届くことを確かめる。"""
        # 線を消したことで、どの食材からも届かなくなった要素を残さない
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

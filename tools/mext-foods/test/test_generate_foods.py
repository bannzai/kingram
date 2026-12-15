"""tools/mext-foods/generate_foods.py のテスト。リポジトリの直下から python3 -m unittest discover -s tools/mext-foods/test で動かす。"""

import json
import sys
import unittest
from decimal import Decimal
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import generate_foods  # noqa: E402

FIXTURE_DIRECTORY = Path(__file__).resolve().parent / "fixtures"


def fiber_row(**values: str) -> dict[str, str]:
    """食物繊維成分表の 1 行。渡さなかった欄は "-" (未測定)"""
    return {identifier: values.get(identifier, "-") for identifier in ["FIBSOL", "FIBINS", "FIB-SDFS", "FIB-SDFP", "FIB-IDF", "STARES"]}


class ParseAmountTests(unittest.TestCase):
    """成分表の欄の文字の読み方"""

    def test_number_and_estimate_are_values(self):
        self.assertEqual(generate_foods.parse_amount("5.7").value, Decimal("5.7"))
        self.assertEqual(generate_foods.parse_amount("(1.3)").value, Decimal("1.3"))
        self.assertEqual(generate_foods.parse_amount("14.0†").value, Decimal("14"))

    def test_binary_float_noise_is_rounded(self):
        self.assertEqual(generate_foods.parse_amount("1.1000000000000001").value, Decimal("1.1"))
        self.assertEqual(generate_foods.parse_amount("7.0000000000000007E-2").value, Decimal("0.07"))

    def test_trace_has_no_value_but_compares_as_zero(self):
        for text in ["Tr", "(Tr)"]:
            amount = generate_foods.parse_amount(text)
            self.assertTrue(amount.is_trace)
            self.assertIsNone(amount.value)
            self.assertEqual(amount.comparable, 0)

    def test_unmeasured_has_no_value(self):
        for text in ["-", "", "*"]:
            amount = generate_foods.parse_amount(text)
            self.assertIsNone(amount.value)
            self.assertFalse(amount.is_trace)
            self.assertIsNone(amount.comparable)


class NutrientIDsTests(unittest.TestCase):
    """食物繊維成分表の値から引く栄養素への線 (documents/DIRECTION.md の 2026-12-13 の行)"""

    def test_bread_gets_resistant_starch_and_insoluble_fiber(self):
        # 食パン (01026)。難消化性でん粉 1.1 g が総量 4.2 g の 1 割以上、不溶性 1.9 g が水溶性 0.4 g 以上
        row = fiber_row(FIBSOL="0.4", FIBINS="1.9", **{"FIB-SDFS": "1.0", "FIB-SDFP": "0.9", "FIB-IDF": "2.3", "STARES": "1.1"})
        self.assertEqual(
            generate_foods.nutrient_ids(row, Decimal("4.2")),
            [generate_foods.RESISTANT_STARCH_ID, generate_foods.INSOLUBLE_FIBER_ID],
        )

    def test_resistant_starch_below_a_tenth_of_total_gets_no_line(self):
        # うどん (01039)。難消化性でん粉 (0.1) は総量 (1.3) の 1 割に満たない
        row = fiber_row(FIBSOL="0.2", FIBINS="0.6", **{"STARES": "(0.1)"})
        self.assertEqual(generate_foods.nutrient_ids(row, Decimal("1.3")), [generate_foods.INSOLUBLE_FIBER_ID])

    def test_resistant_starch_exactly_a_tenth_of_total_gets_a_line(self):
        row = fiber_row(STARES="0.3")
        self.assertEqual(generate_foods.nutrient_ids(row, Decimal("3.0")), [generate_foods.RESISTANT_STARCH_ID])

    def test_equal_soluble_and_insoluble_gets_insoluble_fiber(self):
        # みかん (07027)。水溶性 0.5 g と不溶性 0.5 g
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="0.5", FIBINS="0.5"), Decimal("1.0")), [generate_foods.INSOLUBLE_FIBER_ID])

    def test_soluble_dominant_gets_no_line(self):
        # にんにく (06223)。水溶性 4.1 g が不溶性 2.1 g より多い
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="4.1", FIBINS="2.1"), Decimal("6.2")), [])

    def test_aoac_is_used_when_prosky_is_missing(self):
        # 水溶性は低分子量と高分子量の和 (0.6 + 1.5 = 2.1) で、不溶性 2.1 g と等しい
        row = fiber_row(**{"FIB-SDFS": "0.6", "FIB-SDFP": "1.5", "FIB-IDF": "2.1"})
        self.assertEqual(generate_foods.nutrient_ids(row, Decimal("4.2")), [generate_foods.INSOLUBLE_FIBER_ID])
        row = fiber_row(**{"FIB-SDFS": "0.6", "FIB-SDFP": "1.6", "FIB-IDF": "2.1"})
        self.assertEqual(generate_foods.nutrient_ids(row, Decimal("4.3")), [])

    def test_aoac_is_used_when_one_prosky_column_is_missing(self):
        # プロスキー変法の片方だけに値がある時は、その値を使わず AOAC.2011.25 法で比べる (水溶性 0.5 + 0.5 = 1.0 g、不溶性 2.0 g)
        aoac = {"FIB-SDFS": "0.5", "FIB-SDFP": "0.5", "FIB-IDF": "2.0"}
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="3.0", **aoac), Decimal("3.0")), [generate_foods.INSOLUBLE_FIBER_ID])
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBINS="0.1", **aoac), Decimal("3.0")), [generate_foods.INSOLUBLE_FIBER_ID])

    def test_missing_one_aoac_soluble_column_gets_no_line(self):
        # 水溶性の低分子量と高分子量の片方が無い時は、水溶性が決まらないため線を引かない
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFS": "0.1", "FIB-IDF": "2.0"}), Decimal("2.1")), [])
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFP": "0.1", "FIB-IDF": "2.0"}), Decimal("2.1")), [])

    def test_trace_soluble_compares_as_zero(self):
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="Tr", FIBINS="0.3"), Decimal("0.3")), [generate_foods.INSOLUBLE_FIBER_ID])

    def test_trace_or_zero_insoluble_gets_no_line(self):
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="0", FIBINS="Tr"), Decimal("0.1")), [])
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="0", FIBINS="0"), Decimal("0.1")), [])

    def test_only_total_gets_no_line(self):
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(), Decimal("3.7")), [])
        self.assertEqual(generate_foods.nutrient_ids(None, Decimal("3.7")), [])


class DisplayNameTests(unittest.TestCase):
    """画面に出す名前"""

    def test_major_category_is_removed_and_spaces_are_half_width(self):
        self.assertEqual(generate_foods.display_name("＜畜肉類＞　ぶた　［大型種肉］　ロース　生"), "ぶた ［大型種肉］ ロース 生")

    def test_minor_category_is_kept(self):
        self.assertEqual(generate_foods.display_name("（かんきつ類）　せとか　砂じょう　生"), "（かんきつ類） せとか 砂じょう 生")
        self.assertEqual(generate_foods.display_name("こむぎ　［パン類］　食パン"), "こむぎ ［パン類］ 食パン")


class GeneratedFoodsTests(unittest.TestCase):
    """成分表の行から作る食材の選び方"""

    def test_selection(self):
        foods, excluded = generate_foods.generated_foods(
            [
                {"group": "06", "number": "06001", "name": "あ　生", "FIB-": "2.0"},
                {"group": "06", "number": "06002", "name": "い　生", "FIB-": "(0.4)"},
                {"group": "06", "number": "06003", "name": "う　生", "FIB-": "Tr"},
                {"group": "06", "number": "06004", "name": "え　生", "FIB-": "(0)"},
                {"group": "06", "number": "06005", "name": "お　生", "FIB-": "-"},
                {"group": "18", "number": "18001", "name": "料理", "FIB-": "3.0"},
                {"group": "06", "number": "06084", "name": "ごぼう　根　生", "FIB-": "5.7"},
            ],
            [{"number": "06001", **fiber_row(FIBSOL="0.5", FIBINS="1.5")}],
            common_food_numbers={"06084"},
        )
        self.assertEqual(
            foods,
            [
                {
                    "id": "food:mext-8-2023:06001",
                    "name": "あ 生",
                    "fiberGramsPer100g": 2.0,
                    "role": "grow",
                    "nutrientIDs": [generate_foods.INSOLUBLE_FIBER_ID],
                    "isCommon": False,
                },
                {"id": "food:mext-8-2023:06002", "name": "い 生", "fiberGramsPer100g": 0.4, "nutrientIDs": [], "isCommon": False},
            ],
        )
        self.assertEqual([number for number, _, _ in excluded], ["06003"])

    def test_foods_and_excluded_are_in_food_number_order(self):
        # 成分表の掲載の順 (01206 → 01207 → 01205 のように番号の順でない所がある) ではなく、食品番号の順に並べる
        foods, excluded = generate_foods.generated_foods(
            [
                {"group": "01", "number": "01206", "name": "か", "FIB-": "1.0"},
                {"group": "01", "number": "01207", "name": "き", "FIB-": "Tr"},
                {"group": "01", "number": "01205", "name": "く", "FIB-": "1.0"},
                {"group": "01", "number": "01204", "name": "け", "FIB-": "Tr"},
            ],
            [],
            common_food_numbers=set(),
        )
        self.assertEqual([food["id"] for food in foods], ["food:mext-8-2023:01205", "food:mext-8-2023:01206"])
        self.assertEqual([number for number, _, _ in excluded], ["01204", "01207"])


class RealTablesTests(unittest.TestCase):
    """同梱の Master.json と、リポジトリに置いた成分表の Excel との突き合わせ"""

    @classmethod
    def setUpClass(cls):
        """成分表の 2 つの Excel と Master.json を 1 回だけ読み、テストの間で使い回す"""
        cls.standard_rows = generate_foods.food_rows_by_identifier(
            generate_foods.read_first_sheet_rows(generate_foods.STANDARD_TABLE_PATH), ["FIB-"]
        )
        cls.fiber_rows = generate_foods.food_rows_by_identifier(
            generate_foods.read_first_sheet_rows(generate_foods.FIBER_TABLE_PATH),
            ["FIBSOL", "FIBINS", "FIB-SDFS", "FIB-SDFP", "FIB-IDF", "STARES"],
        )
        cls.master = json.loads(generate_foods.MASTER_PATH.read_text(encoding="utf-8"))
        cls.food_ids = {food["id"] for food in cls.master["foods"]}

    def test_table_has_all_foods(self):
        # 収載食品の総数 2,538 (農林水産省の資料 https://www.maff.go.jp/j/syokuiku/r5/r5_h/book/part2/chap7/b2_c7_3_02.html )
        self.assertEqual(len(self.standard_rows), 2538)

    def test_master_and_excluded_list_are_up_to_date(self):
        master_text, excluded_text = generate_foods.render_master(self.master, self.standard_rows, self.fiber_rows)
        self.assertEqual(generate_foods.MASTER_PATH.read_text(encoding="utf-8"), master_text, "generate_foods.py を実行し直していない")
        self.assertEqual(generate_foods.EXCLUDED_PATH.read_text(encoding="utf-8"), excluded_text, "generate_foods.py を実行し直していない")

    def test_every_food_with_fiber_outside_prepared_foods_is_in_master_or_excluded_with_a_reason(self):
        excluded_numbers = {
            line.split("\t")[0]: line.split("\t")[2]
            for line in generate_foods.EXCLUDED_PATH.read_text(encoding="utf-8").splitlines()[1:]
        }
        for row in self.standard_rows:
            amount = generate_foods.parse_amount(row["FIB-"])
            if row["group"] == "18" or not (amount.is_trace or (amount.value or 0) > 0):
                continue
            with self.subTest(number=row["number"]):
                self.assertTrue(
                    f"food:mext-8-2023:{row['number']}" in self.food_ids or excluded_numbers.get(row["number"]),
                    f"{row['number']} {row['name']} が Master.json にも入れない一覧にも無い",
                )

    def test_no_prepared_food_is_generated(self):
        self.assertEqual(
            [
                food["id"]
                for food in self.master["foods"]
                if food["id"] in {f"food:mext-8-2023:{row['number']}" for row in self.standard_rows if row["group"] == "18"}
            ],
            [],
        )

    def test_foods_before_issue_122_are_unchanged(self):
        # 起票の時点 (origin/main 5cb58de) の 68 品目の ID・名前・栄養素への線。保存した記録が ID で参照するため変えない
        before = json.loads((FIXTURE_DIRECTORY / "foods-before-issue-122.json").read_text(encoding="utf-8"))
        self.assertEqual(len(before), 68)
        foods_by_id = {food["id"]: food for food in self.master["foods"]}
        for food in before:
            with self.subTest(id=food["id"]):
                self.assertIn(food["id"], foods_by_id)
                self.assertEqual(foods_by_id[food["id"]]["name"], food["name"])
                self.assertEqual(foods_by_id[food["id"]]["nutrientIDs"], food["nutrientIDs"])

    def test_rule_reproduces_lines_of_foods_added_on_2026_12_13(self):
        # 2026-12-13 に成分表の値だけから線を決めて足した 27 品目 (Kingram/Resources/README.md)。同じ決まりで同じ線になる
        standard_by_number = {row["number"]: row for row in self.standard_rows}
        fiber_by_number = {row["number"]: row for row in self.fiber_rows}
        foods_by_id = {food["id"]: food for food in self.master["foods"]}
        for number in "07012 07027 07116 01026 01039 01128 01064 06086 06233 06312 06182 06065 06191 06245 06049 06176 06016 06291 06226 06134 02019 02011 04024 04002 08016 08025 05014".split():
            with self.subTest(number=number):
                self.assertEqual(
                    generate_foods.nutrient_ids(fiber_by_number[number], generate_foods.parse_amount(standard_by_number[number]["FIB-"]).value),
                    foods_by_id[f"food:mext-8-2023:{number}"]["nutrientIDs"],
                )

    def test_fiber_of_every_food_equals_the_table(self):
        standard_by_number = {row["number"]: row for row in self.standard_rows}
        for food in self.master["foods"]:
            with self.subTest(id=food["id"]):
                amount = generate_foods.parse_amount(standard_by_number[food["id"].removeprefix("food:mext-8-2023:")]["FIB-"])
                self.assertEqual(Decimal(str(food["fiberGramsPer100g"])), amount.value or Decimal(0))


if __name__ == "__main__":
    unittest.main()

"""tools/mext-foods/generate_foods.py のテスト。リポジトリの直下から python3 -m unittest discover -s tools/mext-foods/test で動かす。"""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from decimal import Decimal
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import generate_foods  # noqa: E402

# 前の版で配った食材と ID を写した JSON の置き場所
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

    def test_equal_soluble_and_insoluble_gets_both_fibers(self):
        # みかん (07027)。水溶性 0.5 g と不溶性 0.5 g で、不溶性が水溶性以上・水溶性が和の 3 割以上
        self.assertEqual(
            generate_foods.nutrient_ids(fiber_row(FIBSOL="0.5", FIBINS="0.5"), Decimal("1.0")),
            [generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID],
        )

    def test_soluble_dominant_gets_only_soluble_fiber(self):
        # にんにく (06223)。水溶性 4.1 g が不溶性 2.1 g より多い
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="4.1", FIBINS="2.1"), Decimal("6.2")), [generate_foods.SOLUBLE_FIBER_ID])

    def test_soluble_exactly_three_tenths_gets_soluble_fiber(self):
        # 境界: 水溶性 0.3 g が和 1.0 g のちょうど 3 割で線が付き、0.29 g (3 割未満) では付かない
        self.assertEqual(
            generate_foods.nutrient_ids(fiber_row(FIBSOL="0.3", FIBINS="0.7"), Decimal("1.0")),
            [generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID],
        )
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="0.29", FIBINS="0.71"), Decimal("1.0")), [generate_foods.INSOLUBLE_FIBER_ID])

    def test_zero_soluble_and_insoluble_gets_no_fiber_line(self):
        # 境界: 水溶性も不溶性も Tr (0 とみなす) の時は、和の 3 割 (0) 以上でも水溶性の線を付けない
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="Tr", FIBINS="Tr"), Decimal("0.1")), [])

    def test_aoac_is_used_when_prosky_is_missing(self):
        # 水溶性は低分子量と高分子量の和 (0.6 + 1.5 = 2.1) で、不溶性 2.1 g と等しい
        row = fiber_row(**{"FIB-SDFS": "0.6", "FIB-SDFP": "1.5", "FIB-IDF": "2.1"})
        self.assertEqual(generate_foods.nutrient_ids(row, Decimal("4.2")), [generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID])
        row = fiber_row(**{"FIB-SDFS": "0.6", "FIB-SDFP": "1.6", "FIB-IDF": "2.1"})
        self.assertEqual(generate_foods.nutrient_ids(row, Decimal("4.3")), [generate_foods.SOLUBLE_FIBER_ID])

    def test_aoac_is_used_when_one_prosky_column_is_missing(self):
        # プロスキー変法の片方だけに値がある時は、その値を使わず AOAC.2011.25 法で比べる (水溶性 0.5 + 0.5 = 1.0 g、不溶性 2.0 g。水溶性は和の 3 割以上)
        aoac = {"FIB-SDFS": "0.5", "FIB-SDFP": "0.5", "FIB-IDF": "2.0"}
        both = [generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID]
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="3.0", **aoac), Decimal("3.0")), both)
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBINS="0.1", **aoac), Decimal("3.0")), both)

    def test_missing_one_aoac_column_gets_no_fiber_type_line(self):
        # AOAC.2011.25 法の低分子量・高分子量・不溶性のどれかが無い時は、水溶性も不溶性も決まらないため、どちらの線も引かない
        for columns in ({"FIB-SDFS": "0.1", "FIB-IDF": "2.0"}, {"FIB-SDFP": "0.1", "FIB-IDF": "2.0"}, {"FIB-SDFS": "0.1", "FIB-SDFP": "1.0"}):
            with self.subTest(columns=columns):
                self.assertEqual(generate_foods.nutrient_ids(fiber_row(**columns), Decimal("2.1")), [])
                self.assertEqual(generate_foods.soluble_and_insoluble(fiber_row(**columns)), (None, None))

    def test_seaweed_not_separated_gets_no_amount_and_no_line(self):
        # 成分表が「高分子量水溶性食物繊維と不溶性食物繊維は分別していない」と備考に書く海藻の形。片方の欄の数は 2 つの種類を合わせた量のため、
        # 種類ごとの量も線も持たない (乾燥わかめ 09040: 低分子量 0.2・高分子量の欄 29.5、まこんぶ 素干し 09017: 低分子量 0.1・不溶性の欄 32.1)
        wakame = fiber_row(**{"FIB-SDFS": "0.2", "FIB-SDFP": "29.5"})
        kombu = fiber_row(**{"FIB-SDFS": "0.1", "FIB-IDF": "32.1"})
        self.assertEqual(generate_foods.nutrient_ids(wakame, Decimal("29.8")), [])
        self.assertEqual(generate_foods.nutrient_ids(kombu, Decimal("32.1")), [])
        self.assertEqual(generate_foods.fiber_type_grams(wakame), {})
        self.assertEqual(generate_foods.fiber_type_grams(kombu), {})
        # 境界: 3 つの欄がそろえば量と線が付く (水溶性 0.2 + 0.1 = 0.3 g が和 1.0 g の 3 割、不溶性 0.7 g が水溶性以上)
        self.assertEqual(
            generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFS": "0.2", "FIB-SDFP": "0.1", "FIB-IDF": "0.7"}), Decimal("1.0")),
            [generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID],
        )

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


class RichTextTests(unittest.TestCase):
    """xlsx の文字列の要素の読み方"""

    # テストで組み立てる xlsx の要素に付ける名前空間
    NAMESPACE = generate_foods.SPREADSHEET_NAMESPACE

    def test_phonetic_reading_is_not_part_of_the_text(self):
        element = generate_foods.ET.fromstring(
            f'<si xmlns="{self.NAMESPACE}"><t>低カロリータイプ</t><rPh sb="0" eb="1"><t>カラダ</t></rPh></si>'
        )
        self.assertEqual(generate_foods.rich_text(element), "低カロリータイプ")

    def test_formatted_runs_are_joined_in_order(self):
        element = generate_foods.ET.fromstring(
            f'<is xmlns="{self.NAMESPACE}"><r><t>じゃがいも</t></r><r><t>　生</t></r><rPh><t>ジャガイモ</t></rPh></is>'
        )
        self.assertEqual(generate_foods.rich_text(element), "じゃがいも　生")

    def test_missing_element_is_empty(self):
        self.assertEqual(generate_foods.rich_text(None), "")


class RenderMasterTests(unittest.TestCase):
    """今の Master.json の検査"""

    def test_food_without_boolean_is_common_stops_before_writing(self):
        master = {"foods": [{"id": "food:kingram:egg", "name": "卵", "fiberGramsPer100g": 0, "nutrientIDs": []}]}
        with self.assertRaisesRegex(ValueError, "food:kingram:egg"):
            generate_foods.render_master(master, [], [], [], {"links": []}, {})

    def test_string_is_common_stops_before_writing(self):
        master = {"foods": [{"id": "food:kingram:egg", "name": "卵", "fiberGramsPer100g": 0, "nutrientIDs": [], "isCommon": "true"}]}
        with self.assertRaisesRegex(ValueError, "food:kingram:egg"):
            generate_foods.render_master(master, [], [], [], {"links": []}, {})

    def test_boolean_is_common_is_accepted(self):
        master = {"foods": [{"id": "food:kingram:egg", "name": "卵", "fiberGramsPer100g": 0, "nutrientIDs": [], "isCommon": True}]}
        master_text, _ = generate_foods.render_master(master, [], [], [], {"links": []}, {})
        self.assertEqual([food["id"] for food in json.loads(master_text)["foods"]], ["food:kingram:egg"])


class MainTests(unittest.TestCase):
    """コマンドの入口"""

    def run_main(self, arguments: list[str], **paths: Path) -> int:
        """generate_foods の置き場所の定数を `paths` に差し替え、`arguments` で main を実行した exit code を返す"""
        originals = {name: getattr(generate_foods, name) for name in paths}
        original_argv = sys.argv
        try:
            for name, path in paths.items():
                setattr(generate_foods, name, path)
            sys.argv = ["generate_foods.py", *arguments]
            return generate_foods.main()
        finally:
            for name, path in originals.items():
                setattr(generate_foods, name, path)
            sys.argv = original_argv

    def test_help_is_shown_without_reading_workbooks(self):
        with tempfile.TemporaryDirectory() as directory, contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(SystemExit) as raised:
                self.run_main(["--help"], STANDARD_TABLE_PATH=Path(directory) / "missing.xlsx", FIBER_TABLE_PATH=Path(directory) / "missing.xlsx")
        self.assertEqual(raised.exception.code, 0)

    def test_check_fails_when_only_line_endings_differ(self):
        with tempfile.TemporaryDirectory() as directory:
            master_path = Path(directory) / "Master.json"
            excluded_path = Path(directory) / "excluded-foods.tsv"
            master_path.write_bytes(generate_foods.MASTER_PATH.read_bytes())
            excluded_path.write_bytes(generate_foods.EXCLUDED_PATH.read_bytes())
            paths = {"MASTER_PATH": master_path, "EXCLUDED_PATH": excluded_path, "REPOSITORY_ROOT": Path(directory)}
            with contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(self.run_main(["--check"], **paths), 0)
                excluded_path.write_bytes(excluded_path.read_bytes().replace(b"\n", b"\r\n"))
                self.assertEqual(self.run_main(["--check"], **paths), 1)


class WriteReplacingTests(unittest.TestCase):
    """書き込みの置き換え"""

    def test_failed_replace_keeps_previous_text_and_leaves_no_temporary_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Master.json"
            path.write_text("前の中身", encoding="utf-8")
            original_replace = Path.replace

            def failing_replace(self, target):
                """置き換えの失敗を起こす Path.replace の差し替え。常に OSError を投げる"""
                raise OSError("置き換えに失敗")

            Path.replace = failing_replace
            try:
                with self.assertRaises(OSError):
                    generate_foods.write_replacing(path, "新しい中身")
            finally:
                Path.replace = original_replace
            self.assertEqual(path.read_text(encoding="utf-8"), "前の中身")
            self.assertEqual(sorted(child.name for child in Path(directory).iterdir()), ["Master.json"])


class CommonFoodWithTableLinksTests(unittest.TestCase):
    """1 品ずつ選んだ食材に、成分表の決まりの線を足すこと"""

    # 手で書いた線と量の目安を持つ、1 品ずつ選んだ食材の見本
    BURDOCK = {
        "id": "food:mext-8-2023:06084",
        "name": "ごぼう",
        "fiberGramsPer100g": 5.7,
        "nutrientIDs": ["nutrient:kingram:resistant-starch", "nutrient:kingram:inulin"],
        "amountGuide": {"unit": "1 本", "grossGrams": 180, "refusePercent": 10},
        "isCommon": True,
    }

    def test_hand_written_links_stay_first_and_table_links_are_added(self):
        """手で書いた線を前に残し、成分表の決まりの線を後ろに足すことを確かめる。"""
        # 手で書いた難消化でんぷんは成分表の決まりに合わない (総量 5.7 g の 1 割未満) が、owner の決定 (2026-12-16) で消さずに残り、
        # 不溶性食物繊維と水溶性食物繊維 (2.3 g が和 5.7 g の 3 割以上) が後ろに付く
        food = generate_foods.common_food_with_table_links(
            self.BURDOCK, {"FIB-": "5.7"}, fiber_row(FIBSOL="2.3", FIBINS="3.4", STARES="0.1")
        )
        self.assertEqual(
            food["nutrientIDs"],
            [generate_foods.RESISTANT_STARCH_ID, "nutrient:kingram:inulin", generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID],
        )
        self.assertEqual(food["role"], "grow")
        self.assertEqual(
            list(food),
            [
                "id", "name", "fiberGramsPer100g", "solubleFiberGramsPer100g", "insolubleFiberGramsPer100g", "resistantStarchGramsPer100g",
                "role", "nutrientIDs", "amountGuide", "isCommon",
            ],
        )
        self.assertEqual(
            (food["solubleFiberGramsPer100g"], food["insolubleFiberGramsPer100g"], food["resistantStarchGramsPer100g"]), (2.3, 3.4, 0.1)
        )

    def test_table_link_already_written_is_not_added_twice(self):
        """成分表の決まりに当たる線が手で書いてある時、同じ線を 2 本にしないことを確かめる。"""
        # 境界: 決まりに当たる不溶性食物繊維が既に書いてある (前回の実行で足した) 食材を、もう一度通しても同じ結果になる
        food = generate_foods.common_food_with_table_links(
            {**self.BURDOCK, "nutrientIDs": ["nutrient:kingram:inulin", generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID]},
            {"FIB-": "5.7"},
            fiber_row(FIBSOL="2.3", FIBINS="3.4"),
        )
        self.assertEqual(food["nutrientIDs"], ["nutrient:kingram:inulin", generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID])

    def test_food_without_any_link_loses_grow_role(self):
        """線が 1 本も無くなった食材から育菌の印が外れることを確かめる。"""
        # 水溶性と不溶性の値が無い食材 (手で書いた線も無い) は線が無くなり、育菌の印も外れる
        food = generate_foods.common_food_with_table_links(
            {**self.BURDOCK, "role": "grow", "nutrientIDs": []}, {"FIB-": "3.6"}, fiber_row()
        )
        self.assertEqual(food["nutrientIDs"], [])
        self.assertNotIn("role", food)

    def test_decrease_links_are_kept_and_do_not_give_grow_role(self):
        """菌が減る方向の線 (decreasedBacteriumIDs) を持つ食材 (肉) は、線をそのまま残し、育菌の印を付けないことを確かめる。"""
        # 食物繊維が 0 の肉 (牛肉 11051) は栄養素への線が無く、菌が減る方向の線だけを持つ
        decreased = ["bacterium:genus:eubacterium", "bacterium:genus:ruminococcus"]
        food = generate_foods.common_food_with_table_links(
            {"id": "food:mext-8-2023:11051", "name": "牛肉", "fiberGramsPer100g": 0.0, "nutrientIDs": [], "decreasedBacteriumIDs": decreased, "isCommon": True},
            {"FIB-": "(0)"},
            None,
        )
        self.assertEqual(food["decreasedBacteriumIDs"], decreased)
        self.assertEqual(food["nutrientIDs"], [])
        self.assertNotIn("role", food)
        self.assertEqual(list(food), ["id", "name", "fiberGramsPer100g", "nutrientIDs", "decreasedBacteriumIDs", "isCommon"])

    def test_food_without_decrease_links_gets_no_decrease_key(self):
        """菌が減る方向の線を持たない食材 (ごぼう) に、空の decreasedBacteriumIDs を足さないことを確かめる。"""
        self.assertNotIn("decreasedBacteriumIDs", generate_foods.common_food_with_table_links(self.BURDOCK, {"FIB-": "5.7"}, fiber_row(FIBSOL="2.3", FIBINS="3.4")))

    def test_add_food_keeps_hand_written_links_and_role(self):
        """補菌の食材に成分表の決まりの線を付けず、印と手で書いた線を残すことを確かめる。"""
        # 似ているが引き直さない側: 補菌の食材 (納豆) は不溶性が多くても成分表の線を付けず (前に付いていれば外し)、納豆菌の取り分を減らさない
        food = generate_foods.common_food_with_table_links(
            {**self.BURDOCK, "role": "add", "nutrientIDs": ["nutrient:kingram:live-natto-bacteria", generate_foods.INSOLUBLE_FIBER_ID]},
            {"FIB-": "6.7"},
            fiber_row(FIBSOL="2.3", FIBINS="4.4"),
        )
        self.assertEqual(food["role"], "add")
        self.assertEqual(food["nutrientIDs"], ["nutrient:kingram:live-natto-bacteria"])
        self.assertEqual((food["solubleFiberGramsPer100g"], food["insolubleFiberGramsPer100g"]), (2.3, 4.4))

    def test_food_without_fiber_gets_no_table_links(self):
        """食物繊維総量が 0 の食材に成分表の決まりの線を付けないことを確かめる。"""
        # 境界: 成分表の行はあるが食物繊維総量が 0 (卵) は、不溶性の列に値があっても線を付けない
        food = generate_foods.common_food_with_table_links(
            {**self.BURDOCK, "role": "grow", "nutrientIDs": []}, {"FIB-": "0"}, fiber_row(FIBSOL="0", FIBINS="0.1")
        )
        self.assertEqual(food["nutrientIDs"], [])
        self.assertNotIn("role", food)

    def test_food_missing_from_tables_keeps_only_hand_written_links(self):
        """成分表に行の無い食材は、手で書いた線だけを残すことを確かめる。"""
        food = generate_foods.common_food_with_table_links(self.BURDOCK, None, None)
        self.assertEqual(food["nutrientIDs"], [generate_foods.RESISTANT_STARCH_ID, "nutrient:kingram:inulin"])
        self.assertEqual(food["role"], "grow")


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
            [{"number": "06001", **fiber_row(FIBSOL="0.5", FIBINS="1.5", STARES="Tr")}],
            common_food_numbers={"06084"},
            hand_links={},
        )
        self.assertEqual(
            foods,
            [
                {
                    "id": "food:mext-8-2023:06001",
                    "name": "あ 生",
                    "fiberGramsPer100g": 2.0,
                    "solubleFiberGramsPer100g": 0.5,
                    "insolubleFiberGramsPer100g": 1.5,
                    "resistantStarchGramsPer100g": 0.0,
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
            hand_links={},
        )
        self.assertEqual([food["id"] for food in foods], ["food:mext-8-2023:01205", "food:mext-8-2023:01206"])
        self.assertEqual([number for number, _, _ in excluded], ["01204", "01207"])

    def test_hand_links_come_before_table_links_without_duplicates(self):
        # 出典の一覧の線を成分表の決まりの線より前に引き、両方にある線 (不溶性食物繊維) は 1 本にする。
        # 線の無い食材 (06002) にも手の線は引く。手の線の無い食材 (06003) は決まりの線だけ
        foods, _ = generate_foods.generated_foods(
            [
                {"group": "06", "number": "06001", "name": "あ", "FIB-": "2.0"},
                {"group": "06", "number": "06002", "name": "い", "FIB-": "1.0"},
                {"group": "06", "number": "06003", "name": "う", "FIB-": "2.0"},
            ],
            [{"number": "06001", **fiber_row(FIBSOL="0.5", FIBINS="1.5", STARES="Tr")}, {"number": "06003", **fiber_row(FIBSOL="0.5", FIBINS="1.5", STARES="Tr")}],
            common_food_numbers=set(),
            hand_links={
                "food:mext-8-2023:06001": ["nutrient:kingram:polyphenol", generate_foods.INSOLUBLE_FIBER_ID],
                "food:mext-8-2023:06002": ["nutrient:kingram:alginate"],
            },
        )
        self.assertEqual(
            [food["nutrientIDs"] for food in foods],
            [
                ["nutrient:kingram:polyphenol", generate_foods.INSOLUBLE_FIBER_ID],
                ["nutrient:kingram:alginate"],
                [generate_foods.INSOLUBLE_FIBER_ID],
            ],
        )


class HandLinksByFoodTests(unittest.TestCase):
    """出典の一覧から食材ごとの手の線を引く"""

    def test_only_increase_lines_from_foods_in_order(self):
        """食材からの菌が増える方向の線だけを、一覧の順に食材ごとに集める (菌が減る方向の線と栄養素からの線は入れない)"""
        self.assertEqual(
            generate_foods.hand_links_by_food(
            {
                "links": [
                    {"from": "food:mext-8-2023:06084", "to": "nutrient:kingram:inulin"},
                    {"from": "nutrient:kingram:inulin", "to": "bacterium:kingram:bifidobacterium"},
                    {"from": "food:mext-8-2023:11051", "to": "bacterium:kingram:bacteroides", "direction": "decrease"},
                    {"from": "food:mext-8-2023:06084", "to": "nutrient:kingram:polyphenol"},
                ]
            }
            ),
            {"food:mext-8-2023:06084": ["nutrient:kingram:inulin", "nutrient:kingram:polyphenol"]},
        )

    def test_increase_line_to_non_nutrient_is_error(self):
        """食材から栄養素でないもの (菌) への菌が増える方向の線があると失敗する"""
        with self.assertRaisesRegex(ValueError, "栄養素でないもの"):
            generate_foods.hand_links_by_food({"links": [{"from": "food:mext-8-2023:06084", "to": "bacterium:kingram:bifidobacterium"}]})

    def test_empty_links(self):
        """線の無い一覧からは何も集めない"""
        self.assertEqual(generate_foods.hand_links_by_food({"links": []}), {})


class ReadPickerFoodsTests(unittest.TestCase):
    """食材を選ぶ画面に出す食材の表の読み方"""

    def read(self, text: str) -> dict[str, str]:
        """表の中身 `text` を一時ファイルに書いて read_picker_foods で読んだ結果を返す"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "picker-foods.tsv"
            path.write_text(text, encoding="utf-8")
            return generate_foods.read_picker_foods(path)

    def test_reads_rows_after_header(self):
        """見出しの行の後の行を、食品番号から食材の名前への対応として読む"""
        self.assertEqual(
            self.read("食品番号\t食材の名前\tふだん食べる理由\n06084\tごぼう\t煮物で食べる\n07107\tバナナ\tそのまま食べる\n"),
            {"06084": "ごぼう", "07107": "バナナ"},
        )

    def test_header_only_is_empty(self):
        """見出しの行だけの表は空として読む"""
        self.assertEqual(self.read("食品番号\t食材の名前\tふだん食べる理由\n"), {})

    def test_blank_reason_is_error(self):
        """ふだん食べる理由が空白の行があると失敗する"""
        with self.assertRaisesRegex(ValueError, "理由が無い: 06084"):
            self.read("食品番号\t食材の名前\tふだん食べる理由\n06084\tごぼう\t \n")

    def test_duplicate_number_is_error(self):
        """同じ食品番号が 2 回書かれていると失敗する"""
        with self.assertRaisesRegex(ValueError, "2 回書かれている: 06084"):
            self.read("食品番号\t食材の名前\tふだん食べる理由\n06084\tごぼう\ta\n06084\tごぼう\tb\n")


class WithPickerMarksTests(unittest.TestCase):
    """食材を選ぶ画面に出す印と検索に当てる名前"""

    def test_marks_picked_foods_and_adds_other_source_names(self):
        """表にある食材だけに印を付け、成分表の名前のうち食材の名前と違うものを検索に当てる名前にする"""
        marked = generate_foods.with_picker_marks(
            [
            {"id": "food:mext-8-2023:01015", "name": "小麦粉", "mergedFoodIDs": ["food:mext-8-2023:01016", "food:mext-8-2023:01018"]},
            {"id": "food:mext-8-2023:06247", "name": "パプリカ"},
            {"id": "food:mext-8-2023:06084", "name": "ごぼう"},
            {"id": "food:mext-8-2023:09001", "name": "あおさ"},
            {"id": "food:mext-8-2023:09099", "name": "こんぶ"},
            ],
            {"01015": "小麦粉", "06247": "パプリカ", "06084": "ごぼう", "09099": "こんぶ"},
            {
                "01015": "＜小麦粉＞　薄力粉　１等",
                "01016": "＜小麦粉＞　薄力粉　２等",
                "01018": "＜小麦粉＞　中力粉　１等",
                "06247": "（ピーマン類）　赤ピーマン　果実　生",
                "09001": "あおさ　素干し",
                "09099": "こんぶ",
            },
        )
        self.assertEqual([food["isPickable"] for food in marked], [True, True, True, False, True])
        self.assertEqual(
            marked[0]["searchNames"],
            ["薄力粉 １等", "薄力粉 ２等", "中力粉 １等"],
        )
        self.assertEqual(marked[1]["searchNames"], ["（ピーマン類） 赤ピーマン 果実 生"])
        # 成分表の名前の無い食材 (1 品ずつ選んだ食材) と、画面に出さない食材は検索に当てる名前を持たない
        self.assertNotIn("searchNames", marked[2])
        self.assertNotIn("searchNames", marked[3])
        # 成分表の名前が食材の名前と同じなら、検索に当てる名前は無い
        self.assertNotIn("searchNames", marked[4])

    def test_unknown_number_is_error(self):
        """表の食品番号が食材に無いと失敗する"""
        with self.assertRaisesRegex(ValueError, "99999"):
            generate_foods.with_picker_marks([{"id": "food:mext-8-2023:06084", "name": "ごぼう"}], {"99999": "ごぼう"}, {})

    def test_mismatched_name_is_error(self):
        """表の食材の名前が食材の名前と違うと失敗する"""
        with self.assertRaisesRegex(ValueError, "06084 にんじん"):
            generate_foods.with_picker_marks([{"id": "food:mext-8-2023:06084", "name": "ごぼう"}], {"06084": "にんじん"}, {})


def generated_food(number: str) -> dict:
    """成分表から作った食材 (generated_foods の結果の 1 件) の、まとめるテストに要る項目だけを持つもの"""
    return {"id": f"food:mext-8-2023:{number}", "name": "成分表の名前", "fiberGramsPer100g": 1.0, "nutrientIDs": [], "isCommon": False}


class RuleNameTests(unittest.TestCase):
    """成分表の食品名から、同じ食材をまとめる決まりで作る名前"""

    def test_state_words_category_and_part_are_removed(self):
        self.assertEqual(generate_foods.rule_name("（だいこん類）　だいこん　根　皮つき　ゆで"), ("だいこん", ("根",)))
        self.assertEqual(generate_foods.rule_name("ほうれんそう　葉　冬採り　生"), ("ほうれんそう", ("葉",)))

    def test_word_that_names_a_different_food_is_kept(self):
        # 漬物・ジャムは調理の状態ではなく別の食べ物
        self.assertEqual(generate_foods.rule_name("かぶ　漬物　塩漬　根　皮つき"), ("かぶ 漬物 塩漬", ("根",)))
        self.assertEqual(generate_foods.rule_name("りんご　ジャム"), ("りんご ジャム", ()))

    def test_material_prefix_is_removed_only_before_a_product_name(self):
        self.assertEqual(generate_foods.rule_name("こむぎ　［パン類］　ロールパン"), ("ロールパン", ()))
        self.assertEqual(generate_foods.rule_name("そば　そば　生"), ("そば", ()))
        self.assertEqual(generate_foods.rule_name("えだまめ　生"), ("えだまめ", ()))

    def test_juice_ratio_is_removed(self):
        self.assertEqual(generate_foods.rule_name("（かんきつ類）　グレープフルーツ　果実飲料　50%果汁入り飲料"), ("グレープフルーツ 果実飲料", ()))


class TableNameTests(unittest.TestCase):
    """まとめた食材の名前の表の当て方"""

    def test_number_row_wins_over_pattern_row(self):
        rules = [("かぼちゃ.*", "かぼちゃ"), ("05006", "かぼちゃの種")]
        self.assertEqual(generate_foods.table_name("05006", "かぼちゃ", rules), "かぼちゃの種")
        self.assertEqual(generate_foods.table_name("06046", "かぼちゃ", rules), "かぼちゃ")

    def test_pattern_matches_the_whole_name_and_first_row_wins(self):
        rules = [("わかめ くきわかめ", "くきわかめ"), ("わかめ.*", "わかめ"), ("(.+) 茶", r"\1")]
        self.assertEqual(generate_foods.table_name("09046", "わかめ くきわかめ", rules), "くきわかめ")
        self.assertEqual(generate_foods.table_name("09044", "わかめ カットわかめ", rules), "わかめ")
        self.assertEqual(generate_foods.table_name("16033", "玉露 茶", rules), "玉露")
        # 名前の途中だけに当たる行は使わない
        self.assertIsNone(generate_foods.table_name("09050", "くきわかめ 茶漬け", rules))


class MergedFoodsTests(unittest.TestCase):
    """同じ食材の食品を 1 つの食材にまとめる"""

    def test_variants_are_merged_into_the_raw_one_and_keep_their_ids(self):
        foods = generate_foods.merged_foods(
            [],
            [generated_food("06283"), generated_food("06284"), generated_food("06285")],
            {"06283": "めキャベツ　結球葉　ゆで", "06284": "めキャベツ　結球葉　生", "06285": "りんご　ジャム"},
            [],
        )
        self.assertEqual(
            [(food["id"], food["name"], food.get("mergedFoodIDs")) for food in foods],
            [("food:mext-8-2023:06284", "めキャベツ", ["food:mext-8-2023:06283"]), ("food:mext-8-2023:06285", "りんご ジャム", None)],
        )

    def test_common_food_keeps_name_and_takes_same_rule_name_and_table_name(self):
        foods = generate_foods.merged_foods(
            [{"id": "food:mext-8-2023:06134", "name": "だいこん", "fiberGramsPer100g": 1.3, "nutrientIDs": [], "isCommon": True}],
            [generated_food("06132"), generated_food("06130"), generated_food("06367")],
            {
                "06134": "（だいこん類）　だいこん　根　皮なし　生",
                "06132": "（だいこん類）　だいこん　根　皮つき　生",
                "06130": "（だいこん類）　だいこん　葉　生",
                "06367": "（だいこん類）　だいこん　根　皮なし　生　おろし",
            },
            [("だいこん おろし.*", "だいこん")],
        )
        self.assertEqual(
            [(food["id"], food["name"], food.get("mergedFoodIDs")) for food in foods],
            [
                ("food:mext-8-2023:06134", "だいこん", ["food:mext-8-2023:06132", "food:mext-8-2023:06367"]),
                # 部位が違う食品はまとめず、名前の後ろに部位を付ける
                ("food:mext-8-2023:06130", "だいこん 葉", None),
            ],
        )

    def test_eaten_state_is_kept_as_the_value(self):
        """乾いた状態とゆでた状態をまとめる時は、食べる時の状態 (ゆで) の値を残す。野菜は 生 を残す。"""
        dry, boiled = {**generated_food("08006"), "fiberGramsPer100g": 57.4}, {**generated_food("08007"), "fiberGramsPer100g": 5.2}
        raw, cooked = {**generated_food("06283"), "fiberGramsPer100g": 5.5}, {**generated_food("06284"), "fiberGramsPer100g": 5.2}
        foods = generate_foods.merged_foods(
            [],
            [dry, boiled, raw, cooked],
            {"08006": "（きくらげ類）　きくらげ　乾", "08007": "（きくらげ類）　きくらげ　ゆで", "06283": "めキャベツ　結球葉　生", "06284": "めキャベツ　結球葉　ゆで"},
            [],
        )
        self.assertEqual(
            [(food["id"], food["fiberGramsPer100g"]) for food in foods], [("food:mext-8-2023:06283", 5.5), ("food:mext-8-2023:08007", 5.2)]
        )

    def test_main_part_keeps_the_plain_name(self):
        foods = generate_foods.merged_foods(
            [], [generated_food("06034"), generated_food("06036")], {"06034": "かぶ　葉　生", "06036": "かぶ　根　皮つき　生"}, []
        )
        self.assertEqual([food["name"] for food in foods], ["かぶ 葉", "かぶ"])

    def test_common_foods_with_the_same_rule_name_stop(self):
        with self.assertRaisesRegex(ValueError, "だいこん"):
            generate_foods.merged_foods(
                [
                    {"id": f"food:mext-8-2023:{number}", "name": name, "fiberGramsPer100g": 1.0, "nutrientIDs": [], "isCommon": True}
                    for number, name in [("06132", "だいこん"), ("06134", "大根")]
                ],
                [],
                {"06132": "（だいこん類）　だいこん　根　皮つき　生", "06134": "（だいこん類）　だいこん　根　皮なし　生"},
                [],
            )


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
        cls.food_ids = {food_id for food in cls.master["foods"] for food_id in [food["id"], *food.get("mergedFoodIDs", [])]}

    def test_table_has_all_foods(self):
        # 収載食品の総数 2,538 (農林水産省の資料 https://www.maff.go.jp/j/syokuiku/r5/r5_h/book/part2/chap7/b2_c7_3_02.html )
        self.assertEqual(len(self.standard_rows), 2538)

    def test_master_and_excluded_list_are_up_to_date(self):
        master_text, excluded_text = generate_foods.render_master(
            self.master,
            self.standard_rows,
            self.fiber_rows,
            generate_foods.read_name_rules(generate_foods.MERGED_NAMES_PATH),
            json.loads(generate_foods.CONNECTION_SOURCES_PATH.read_text(encoding="utf-8")),
            generate_foods.read_picker_foods(generate_foods.PICKER_FOODS_PATH),
        )
        # 改行の違い (CRLF) も差分として扱うため、バイト列で比べる
        self.assertEqual(generate_foods.MASTER_PATH.read_bytes(), master_text.encode("utf-8"), "generate_foods.py を実行し直していない")
        self.assertEqual(generate_foods.EXCLUDED_PATH.read_bytes(), excluded_text.encode("utf-8"), "generate_foods.py を実行し直していない")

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

    def test_foods_before_issue_122_keep_id_and_name(self):
        """起票の時点の 68 品目の ID と名前が変わっていないことを確かめる。"""
        # 起票の時点 (origin/main 5cb58de) の 68 品目の ID と名前。保存した記録が ID で参照するため変えない。
        # 栄養素への線は #123 で出典と成分表の決まりに合わせて引き直したため比べない (documents/connection-sources.json)
        before = json.loads((FIXTURE_DIRECTORY / "foods-before-issue-122.json").read_text(encoding="utf-8"))
        self.assertEqual(len(before), 68)
        foods_by_id = {food["id"]: food for food in self.master["foods"]}
        for food in before:
            with self.subTest(id=food["id"]):
                self.assertIn(food["id"], foods_by_id)
                self.assertEqual(foods_by_id[food["id"]]["name"], food["name"])

    def test_common_foods_have_table_links_by_the_rule(self):
        """1 品ずつ選んだ代表の食材の印と線が、成分表の値から決めた期待値と一致することを確かめる。"""
        # 1 品ずつ選んだ食材の線と印。成分表の値 (総量・水溶性・不溶性・難消化性でん粉) から手で決めた期待値で、
        # 決まりに合わない手書きの難消化でんぷんも残る (ごはん)・難消化でんぷんも (食パン・麦ごはん)・手で書いた線が前 (ごぼう・こんにゃく)・
        # 成分表が水溶性と不溶性を分けていないため手で書いたアルギン酸だけ (わかめ)・食物繊維が 0 (卵)・補菌は成分表の線を付けず手で書いた線だけ (みそ・納豆) を並べる
        foods_by_id = {food["id"]: food for food in self.master["foods"]}
        for food_id, (role, links) in {
            "food:mext-8-2023:01088": ("grow", ["nutrient:kingram:resistant-starch", "nutrient:kingram:insoluble-fiber"]),
            "food:mext-8-2023:01026": ("grow", ["nutrient:kingram:resistant-starch", "nutrient:kingram:insoluble-fiber"]),
            "food:mext-8-2023:01170": (
                "grow",
                ["nutrient:kingram:beta-glucan", "nutrient:kingram:resistant-starch", "nutrient:kingram:insoluble-fiber", "nutrient:kingram:soluble-fiber"],
            ),
            "food:mext-8-2023:06084": ("grow", ["nutrient:kingram:inulin", "nutrient:kingram:insoluble-fiber", "nutrient:kingram:soluble-fiber"]),
            "food:mext-8-2023:02003": ("grow", ["nutrient:kingram:glucomannan", "nutrient:kingram:insoluble-fiber"]),
            "food:mext-8-2023:09041": ("grow", ["nutrient:kingram:alginate"]),
            "food:mext-8-2023:12004": (None, []),
            "food:mext-8-2023:17045": ("add", ["nutrient:kingram:live-lactic-acid-bacteria"]),
            "food:mext-8-2023:04046": ("add", ["nutrient:kingram:live-natto-bacteria", "nutrient:kingram:isoflavone"]),
        }.items():
            with self.subTest(id=food_id):
                self.assertEqual((foods_by_id[food_id].get("role"), foods_by_id[food_id]["nutrientIDs"]), (role, links))

    def test_rule_reproduces_lines_of_foods_added_on_2026_12_13(self):
        # 2026-12-13 に成分表の値だけから線を決めて足した 27 品目 (Kingram/Resources/README.md)。同じ決まりで同じ線になる。
        # 後から出典を開いて手で足した線 (ポリフェノール等。issue #169) は出典の一覧にあるため除いて比べる
        standard_by_number = {row["number"]: row for row in self.standard_rows}
        fiber_by_number = {row["number"]: row for row in self.fiber_rows}
        hand_links = generate_foods.hand_links_by_food(json.loads(generate_foods.CONNECTION_SOURCES_PATH.read_text(encoding="utf-8")))
        foods_by_id = {
            food["id"]: {**food, "nutrientIDs": [link for link in food["nutrientIDs"] if link not in hand_links.get(food["id"], [])]}
            for food in self.master["foods"]
        }
        for number in "07012 07027 07116 01026 01039 01128 01064 06086 06233 06312 06182 06065 06191 06245 06049 06176 06016 06291 06226 06134 02019 02011 04024 04002 08016 08025 05014".split():
            with self.subTest(number=number):
                self.assertEqual(
                    generate_foods.nutrient_ids(fiber_by_number[number], generate_foods.parse_amount(standard_by_number[number]["FIB-"]).value),
                    foods_by_id[f"food:mext-8-2023:{number}"]["nutrientIDs"],
                )

    def test_no_id_before_merging_is_lost_and_names_are_unique(self):
        """まとめる前 (origin/main 3f10703) に配った 1,366 品目の ID が、食材の ID かまとめた食品の ID のどちらかに 1 回ずつ残り、
        それ以外の ID は後から手で足した食物繊維が 0 の魚 (issue #171) だけで、名前が重ならないことを確かめる。"""
        before = json.loads((FIXTURE_DIRECTORY / "food-ids-before-merging.json").read_text(encoding="utf-8"))
        self.assertEqual(len(before), 1366)
        self.assertEqual(
            sorted(food_id for food in self.master["foods"] for food_id in [food["id"], *food.get("mergedFoodIDs", [])]),
            sorted(before + ["food:mext-8-2023:10047", "food:mext-8-2023:10154", "food:mext-8-2023:10173"]),
        )
        names = [food["name"] for food in self.master["foods"]]
        self.assertEqual(len(names), len(set(names)))

    def test_trivial_variants_are_one_food(self):
        """owner が挙げた形 (食材は同じで、調理の状態や皮の有無だけが違う食品) が 1 つの食材になっていることを、だいこん・にんじん・キャベツで確かめる。"""
        foods_by_name = {food["name"]: food for food in self.master["foods"]}
        for name, merged_number in [("だいこん", "06133"), ("にんじん", "06213"), ("キャベツ", "06062")]:
            with self.subTest(name=name):
                self.assertIn(f"food:mext-8-2023:{merged_number}", foods_by_name[name]["mergedFoodIDs"])
        self.assertEqual([name for name in foods_by_name if " ゆで" in name or " 皮つき" in name or " 皮なし" in name or name.endswith(" 生")], [])

    def test_different_foods_and_parts_are_not_merged(self):
        """名前が似ているだけの別の食べ物 (メロンとメロンパン)、食物繊維の量が大きく違う部位や干したもの (ゆずの果汁と果皮・バナナと干したバナナ・
        かぶの根の漬物と葉の漬物) が、1 つの食材にまとまっていないことを確かめる。"""
        name_by_number = {
            food_id.removeprefix("food:mext-8-2023:"): food["name"]
            for food in self.master["foods"]
            for food_id in [food["id"], *food.get("mergedFoodIDs", [])]
        }
        for first, second in [("07134", "15132"), ("07142", "07143"), ("07078", "07079"), ("07107", "07108"), ("06040", "06041"), ("04051", "04089"), ("07138", "07139"), ("06134", "06368"), ("01088", "01093"), ("01200", "01202"), ("01093", "01099"), ("06136", "06334"), ("09056", "09021"), ("06129", "06130"), ("06019", "06329"), ("01093", "01091"), ("01098", "01099"), ("01171", "01172")]:
            with self.subTest(first=first, second=second):
                self.assertNotEqual(name_by_number[first], name_by_number[second])
        self.assertEqual(name_by_number["15132"], "メロンパン")
        # おかゆの値は、半つき米ではなく精白米の全かゆ (01093) のもの
        self.assertEqual(next(food["id"] for food in self.master["foods"] if food["name"] == "おかゆ"), "food:mext-8-2023:01093")
        # だいこんの葉の値は、別の野菜の葉だいこん (06129) ではなく、だいこんの葉 (06130) のもの
        self.assertEqual(
            next(food["id"] for food in self.master["foods"] if food["name"] == "だいこん 葉"), "food:mext-8-2023:06130"
        )
        # 番号で名前を付けた食材の、調理の状態だけが違う食品も同じ食材になる
        for first, second in [("05032", "05033"), ("06329", "06330"), ("06169", "06170")]:
            with self.subTest(first=first, second=second):
                self.assertEqual(name_by_number[first], name_by_number[second])
        # 食物繊維は衣のもので、魚の名前だけにすると生の魚に食物繊維があるように見える
        self.assertEqual(name_by_number["10400"], "きすの天ぷら")
        # 残した値は浸出液ではなく茶葉のものなので、飲み物の名前にしない
        self.assertEqual(name_by_number["16043"], "紅茶（茶葉）")

    def test_fiber_of_every_food_equals_the_table(self):
        standard_by_number = {row["number"]: row for row in self.standard_rows}
        for food in self.master["foods"]:
            with self.subTest(id=food["id"]):
                amount = generate_foods.parse_amount(standard_by_number[food["id"].removeprefix("food:mext-8-2023:")]["FIB-"])
                self.assertEqual(Decimal(str(food["fiberGramsPer100g"])), amount.value or Decimal(0))


if __name__ == "__main__":
    unittest.main()

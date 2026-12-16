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

FIXTURE_DIRECTORY = Path(__file__).resolve().parent / "fixtures"
# 線ごとの出典の一覧。成分表の決まりに当たらない線に出典があるかを確かめるため
SOURCES_PATH = Path(__file__).resolve().parents[3] / "documents" / "connection-sources.json"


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

    def test_bread_gets_resistant_starch_and_both_fibers(self):
        # 食パン (01026)。難消化性でん粉 1.1 g が総量 4.2 g の 1 割以上。AOAC.2011.25 法で不溶性 2.3 g が水溶性 1.0 + 0.9 = 1.9 g 以上、
        # 水溶性 1.9 g が和 4.2 g の 3 割以上 (プロスキー変法の水溶性 0.4 g・不溶性 1.9 g なら水溶性の線は付かない)
        row = fiber_row(FIBSOL="0.4", FIBINS="1.9", **{"FIB-SDFS": "1.0", "FIB-SDFP": "0.9", "FIB-IDF": "2.3", "STARES": "1.1"})
        self.assertEqual(
            generate_foods.nutrient_ids(row, Decimal("4.2")),
            [generate_foods.RESISTANT_STARCH_ID, generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID],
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

    def test_aoac_is_used_even_when_prosky_has_values(self):
        # AOAC.2011.25 法の値がある時は、プロスキー変法の値 (両方・片方) があっても AOAC.2011.25 法で比べる
        # (水溶性 0.5 + 0.5 = 1.0 g、不溶性 2.0 g。水溶性は和の 3 割以上)。本表の食物繊維総量がこの法の値で、カードの内訳と総量の測り方を揃えるため
        aoac = {"FIB-SDFS": "0.5", "FIB-SDFP": "0.5", "FIB-IDF": "2.0"}
        both = [generate_foods.INSOLUBLE_FIBER_ID, generate_foods.SOLUBLE_FIBER_ID]
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="0.1", FIBINS="2.9", **aoac), Decimal("3.0")), both)
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBSOL="3.0", **aoac), Decimal("3.0")), both)
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(FIBINS="0.1", **aoac), Decimal("3.0")), both)

    def test_prosky_is_used_when_aoac_is_missing(self):
        # AOAC.2011.25 法の値が無い時は、プロスキー変法の値で比べる (水溶性 0.1 g は和 3.0 g の 3 割に届かない)
        self.assertEqual(
            generate_foods.nutrient_ids(fiber_row(FIBSOL="0.1", FIBINS="2.9"), Decimal("3.0")), [generate_foods.INSOLUBLE_FIBER_ID]
        )

    def test_missing_one_aoac_soluble_column_gets_no_soluble_line(self):
        # 水溶性の低分子量と高分子量の片方が無い時は、水溶性が決まらないため水溶性の線を引かない。
        # 不溶性 2.0 g は、水溶性を総量 2.1 g から引いた最大の 0.1 g と置いても多いため、不溶性の線は引く
        insoluble = [generate_foods.INSOLUBLE_FIBER_ID]
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFS": "0.1", "FIB-IDF": "2.0"}), Decimal("2.1")), insoluble)
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFP": "0.1", "FIB-IDF": "2.0"}), Decimal("2.1")), insoluble)

    def test_only_soluble_value_gets_soluble_line_when_share_holds_at_most_insoluble(self):
        # 乾燥わかめ (09040) の形: AOAC.2011.25 法の水溶性 29.7 g だけがあり、不溶性は総量 29.8 g から引いた最大 0.1 g と置く
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFS": "0.2", "FIB-SDFP": "29.5"}), Decimal("29.8")), [generate_foods.SOLUBLE_FIBER_ID])
        # 境界: 水溶性が総量のちょうど 3 割なら引き、下回れば引かない。不溶性の値が無いため不溶性の線は引かない
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFS": "0.1", "FIB-SDFP": "0.2"}), Decimal("1.0")), [generate_foods.SOLUBLE_FIBER_ID])
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-SDFS": "0.09", "FIB-SDFP": "0.2"}), Decimal("1.0")), [])

    def test_only_insoluble_value_gets_insoluble_line_when_it_exceeds_at_most_soluble(self):
        # まこんぶ 素干し (09017) の形: AOAC.2011.25 法の不溶性 32.1 g だけがあり、水溶性は総量から引いた最大 0 g と置く
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-IDF": "32.1"}), Decimal("32.1")), [generate_foods.INSOLUBLE_FIBER_ID])
        # 境界: 不溶性が総量のちょうど半分なら引き、下回れば引かない。水溶性の値が無いため水溶性の線は引かない
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-IDF": "0.5"}), Decimal("1.0")), [generate_foods.INSOLUBLE_FIBER_ID])
        self.assertEqual(generate_foods.nutrient_ids(fiber_row(**{"FIB-IDF": "0.49"}), Decimal("1.0")), [])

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
            generate_foods.render_master(master, [], [])

    def test_string_is_common_stops_before_writing(self):
        master = {"foods": [{"id": "food:kingram:egg", "name": "卵", "fiberGramsPer100g": 0, "nutrientIDs": [], "isCommon": "true"}]}
        with self.assertRaisesRegex(ValueError, "food:kingram:egg"):
            generate_foods.render_master(master, [], [])

    def test_boolean_is_common_is_accepted(self):
        master = {"foods": [{"id": "food:kingram:egg", "name": "卵", "fiberGramsPer100g": 0, "nutrientIDs": [], "isCommon": True}]}
        master_text, _ = generate_foods.render_master(master, [], [])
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
        # 決まりに合わない前からの難消化でんぷん・不溶性も残り、AOAC.2011.25 法で水溶性 0.9 g が和の 3 割以上のため水溶性も付く (ごはん)・
        # 難消化でんぷんも (食パン・麦ごはん)・手で書いた線が前 (ごぼう・こんにゃく)・
        # 水溶性の値だけがあり水溶性の線だけが付く (わかめ)・食物繊維が 0 (卵)・補菌は成分表の線を付けない (みそ・納豆) を並べる
        foods_by_id = {food["id"]: food for food in self.master["foods"]}
        for food_id, (role, links) in {
            "food:mext-8-2023:01088": (
                "grow",
                ["nutrient:kingram:resistant-starch", "nutrient:kingram:insoluble-fiber", "nutrient:kingram:soluble-fiber"],
            ),
            "food:mext-8-2023:01026": (
                "grow",
                ["nutrient:kingram:resistant-starch", "nutrient:kingram:insoluble-fiber", "nutrient:kingram:soluble-fiber"],
            ),
            "food:mext-8-2023:01170": (
                "grow",
                ["nutrient:kingram:beta-glucan", "nutrient:kingram:resistant-starch", "nutrient:kingram:insoluble-fiber", "nutrient:kingram:soluble-fiber"],
            ),
            "food:mext-8-2023:06084": ("grow", ["nutrient:kingram:inulin", "nutrient:kingram:insoluble-fiber", "nutrient:kingram:soluble-fiber"]),
            "food:mext-8-2023:02003": ("grow", ["nutrient:kingram:glucomannan", "nutrient:kingram:insoluble-fiber"]),
            "food:mext-8-2023:09041": ("grow", ["nutrient:kingram:alginate", "nutrient:kingram:soluble-fiber"]),
            "food:mext-8-2023:12004": (None, []),
            "food:mext-8-2023:17045": ("add", ["nutrient:kingram:live-lactic-acid-bacteria"]),
            "food:mext-8-2023:04046": ("add", ["nutrient:kingram:live-natto-bacteria"]),
        }.items():
            with self.subTest(id=food_id):
                self.assertEqual((foods_by_id[food_id].get("role"), foods_by_id[food_id]["nutrientIDs"]), (role, links))

    def test_foods_added_on_2026_12_13_keep_their_lines_and_get_the_rule_lines(self):
        # 2026-12-13 に成分表のプロスキー変法の値から線を決めて足した 27 品目 (Kingram/Resources/README.md)。今の決まり (AOAC.2011.25 法を先に使う) の線をすべて持ち、
        # 決まりに当たらない線は前から引いていた線を残したもので、出典の一覧 (documents/connection-sources.json) に成分表の値の出典がある (うどん・そばの不溶性)
        standard_by_number = {row["number"]: row for row in self.standard_rows}
        fiber_by_number = {row["number"]: row for row in self.fiber_rows}
        foods_by_id = {food["id"]: food for food in self.master["foods"]}
        sourced = {(link["from"], link["to"]) for link in json.loads(SOURCES_PATH.read_text(encoding="utf-8"))["links"]}
        for number in "07012 07027 07116 01026 01039 01128 01064 06086 06233 06312 06182 06065 06191 06245 06049 06176 06016 06291 06226 06134 02019 02011 04024 04002 08016 08025 05014".split():
            with self.subTest(number=number):
                food_id = f"food:mext-8-2023:{number}"
                rule = generate_foods.nutrient_ids(fiber_by_number[number], generate_foods.parse_amount(standard_by_number[number]["FIB-"]).value)
                self.assertEqual([link for link in foods_by_id[food_id]["nutrientIDs"] if link in rule], rule)
                self.assertEqual([link for link in foods_by_id[food_id]["nutrientIDs"] if link not in rule and (food_id, link) not in sourced], [])
        # 境界: 決まりに当たらず残した線は、うどん・そばの不溶性の 2 本だけ
        self.assertEqual(
            sorted(
                (number, link)
                for number in ("01039", "01128")
                for link in foods_by_id[f"food:mext-8-2023:{number}"]["nutrientIDs"]
                if link not in generate_foods.nutrient_ids(fiber_by_number[number], generate_foods.parse_amount(standard_by_number[number]["FIB-"]).value)
            ),
            [("01039", generate_foods.INSOLUBLE_FIBER_ID), ("01128", generate_foods.INSOLUBLE_FIBER_ID)],
        )

    def test_fiber_of_every_food_equals_the_table(self):
        standard_by_number = {row["number"]: row for row in self.standard_rows}
        for food in self.master["foods"]:
            with self.subTest(id=food["id"]):
                amount = generate_foods.parse_amount(standard_by_number[food["id"].removeprefix("food:mext-8-2023:")]["FIB-"])
                self.assertEqual(Decimal(str(food["fiberGramsPer100g"])), amount.value or Decimal(0))


if __name__ == "__main__":
    unittest.main()

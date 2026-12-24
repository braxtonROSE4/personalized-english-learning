from unittest import TestCase

from audit_window import summarize


class AuditTests(TestCase):
    def test_unit_is_the_word(self):
        rows = list(
            summarize(
                [
                    "SHELF_TERM 0 pace key 3",
                    'LINE_HITS pace ["Formula 1"]',
                    'LINE_CHOICE pace ["Formula 1","Formula 1"]',
                    "FINAL_GATE key false unclear",
                    "FINAL_GATE key true clear",
                    "SENSE_CHECK key false different usage",
                    "SHELF_REPORT done",
                ],
                {},
            )
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0][3], "语义交叉核验未通过")

    def test_fallback_and_missing_grade(self):
        lines = [
            "SHELF_TERM 0 demo key 0",
            "SHELF_OK demo key ref",
            "SHELF_REPORT done",
        ]
        with self.assertRaises(ValueError):
            list(summarize(lines, {}))
        self.assertEqual(
            next(summarize(lines, {"demo": ("B", "weak")}))[3], "独立复审淘汰"
        )

    def test_incomplete_run(self):
        with self.assertRaises(ValueError):
            list(summarize(["SHELF_TERM 0 demo key 0"], {}))

"""The arithmetic of app_stats.py over counted rows (no SQL API): python3 -m unittest scripts/test_app_stats.py"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))

from app_stats import by_tenure, drop_off, funnel, retention, ten_drafts, weekly_active  # noqa: E402


def m(cohort, name, value, count):
    return {"cohort": cohort, "name": name, "value": value, "count": count}


def path(cohort, counts):
    """The app's path milestones: every step passed, skipped ones included."""
    return [m(cohort, "path", step, count) for step, count in counts.items()]


class FunnelTests(unittest.TestCase):
    def test_funnel_counts_each_milestone_once_per_cohort(self):
        rows = [m("2026-W49", "installed", "", 100)] + path("2026-W49", {"onboarding_done": 60, "entry": 30})
        steps = {row["step"]: row for row in funnel(rows) if row["cohort"] == "2026-W49"}
        self.assertEqual(steps["installed"]["count"], 100)
        self.assertEqual(steps["onboarding_done"]["count"], 60)
        self.assertEqual(steps["onboarding_done"]["of_previous"], "60%")
        self.assertEqual(steps["entry"]["of_previous"], "50%")
        self.assertEqual(steps["entry"]["of_installs"], "30%")
        # A step nobody reached or that has no row is left out, not shown as a drop to zero.
        self.assertNotIn("trial_started", steps)

    def test_skipping_never_lifts_a_step_over_the_one_before(self):
        rows = [m("2026-W49", "installed", "", 100)] + path(
            "2026-W49", {"welcome": 95, "currency": 90, "account": 80, "categories": 80, "capture": 80, "onboarding_done": 80}
        )
        for row in funnel(rows):
            if row["of_previous"]:
                self.assertLessEqual(int(row["of_previous"].rstrip("%")), 100, row)

    def test_cohort_with_no_installs_is_skipped(self):
        rows = [m("2026-W48", "entries", "1", 3), m("2026-W49", "installed", "", 10)]
        self.assertEqual({row["cohort"] for row in funnel(rows)}, {"2026-W49"})
        self.assertEqual({row["cohort"] for row in retention([], rows)}, {"2026-W49"})


class DropOffTests(unittest.TestCase):
    def test_drop_off_names_the_step_that_loses_most(self):
        day0 = [m("2026-W49", "installed", "", 100)] + path(
            "2026-W49",
            {"welcome": 95, "currency": 90, "account": 60, "categories": 58, "capture": 55, "onboarding_done": 50, "entry": 15, "reminder": 5},
        )
        rows = [row for row in drop_off(day0) if row["cohort"] == "2026-W49"]
        # From onboarding done to a first entry, 35 of 100 are lost: the biggest step.
        self.assertEqual(rows[0]["step"], "onboarding_done")
        self.assertEqual(rows[0]["lost"], 35)
        self.assertEqual(rows[0]["of_installs"], "35%")
        # From currency to account, 30.
        self.assertEqual(rows[1]["step"], "currency")
        self.assertEqual(rows[1]["lost"], 30)
        # Before the first screen of onboarding.
        self.assertIn("installed", [row["step"] for row in rows])

    def test_skipping_with_the_cross_is_not_a_loss(self):
        # 100 reach currency; 30 close onboarding with ✕ there (the app sends path for every step
        # they skipped), 60 go on by the steps, 10 leave.
        day0 = [m("2026-W49", "installed", "", 100)] + path(
            "2026-W49", {"welcome": 100, "currency": 100, "account": 90, "categories": 90, "capture": 90, "onboarding_done": 90}
        )
        lost = {row["step"]: row["lost"] for row in drop_off(day0)}
        self.assertEqual(lost["currency"], 10)


class RetentionTests(unittest.TestCase):
    def test_retention_by_furthest0(self):
        day0 = [m("2026-W49", "installed", "", 100)] + path("2026-W49", {"onboarding_done": 60, "entry": 40, "reminder": 10})
        returned = [
            {"cohort": "2026-W49", "value": "1", "furthest0": "entry", "count": 12},
            {"cohort": "2026-W49", "value": "1", "furthest0": "reminder", "count": 6},
            {"cohort": "2026-W49", "value": "7", "furthest0": "reminder", "count": 4},
        ]
        rows = {row["furthest0"]: row for row in retention(returned, day0) if row["cohort"] == "2026-W49"}
        # Installs whose furthest day-0 step is the first entry: 40 passed it, 10 went on to the
        # reminder, so 30; 12 of them came back on day 1.
        self.assertEqual(rows["entry"]["installs"], 30)
        self.assertEqual(rows["entry"]["d1"], "40%")
        self.assertEqual(rows["reminder"]["installs"], 10)
        self.assertEqual(rows["reminder"]["d1"], "60%")
        self.assertEqual(rows["reminder"]["d7"], "40%")
        self.assertEqual(rows["all"]["installs"], 100)
        self.assertEqual(rows["all"]["d1"], "18%")

    def test_bases_add_up_to_the_installs(self):
        day0 = [m("2026-W49", "installed", "", 100)] + path(
            "2026-W49", {"welcome": 100, "currency": 100, "account": 90, "categories": 90, "capture": 90, "onboarding_done": 90, "entry": 40}
        )
        rows = [row for row in retention([], day0) if row["furthest0"] != "all"]
        self.assertEqual(sum(row["installs"] for row in rows), 100)


class WeeklyActiveTests(unittest.TestCase):
    def test_days_add_up_to_iso_weeks_split_by_install_age(self):
        rows = [
            {"day": "2026-11-30 00:00:00", "since": 0, "count": 3},
            {"day": "2026-12-06 00:00:00", "since": 12, "count": 2},
            {"day": "2026-12-07 00:00:00", "since": 6, "count": 1},
            {"day": "2026-12-08 00:00:00", "since": 30, "count": "4"},
        ]
        self.assertEqual(weekly_active(rows), [
            {"week": "2026-W49", "active_2plus": 5, "new": 3, "kept": 2},
            {"week": "2026-W50", "active_2plus": 5, "new": 1, "kept": 4},
        ])

    def test_nothing_counted_is_no_week(self):
        self.assertEqual(weekly_active([]), [])


class TenureTests(unittest.TestCase):
    def test_counts_go_to_the_bucket_of_their_day(self):
        def c(counter, since, count, value=""):
            return {"counter": counter, "value": value, "since": since, "count": count}

        rows = [
            c("open", 0, 10), c("open", 6, 2), c("open", 7, 3), c("open", 150, 4),
            c("entry", 45, 5), c("ten", 3, 7, "asked"), c("ten", 3, 9, "notice_hidden"),
            c("active_week", 30, 1),
        ]
        self.assertEqual(by_tenure(rows), [
            {"installed": "0-6", "open": 12, "entry": 0, "ten": 7, "active_week": 0},
            {"installed": "7-29", "open": 3, "entry": 0, "ten": 0, "active_week": 0},
            {"installed": "30-89", "open": 0, "entry": 5, "ten": 0, "active_week": 1},
            {"installed": "90+", "open": 4, "entry": 0, "ten": 0, "active_week": 0},
        ])

    def test_nothing_counted_is_no_bucket(self):
        self.assertEqual(by_tenure([]), [])

class TenDraftsTests(unittest.TestCase):
    def test_columns_and_kept_share(self):
        rows = [
            {"value": "expense:prepared", "count": "10"},
            {"value": "expense:saved", "count": "7"},
            {"value": "expense:undone", "count": "1"},
            {"value": "budget:prepared", "count": "2"},
            {"value": "budget:failed", "count": "1"},
            {"value": "bogus", "count": "5"},
        ]
        out = ten_drafts(rows)
        self.assertEqual([e["kind"] for e in out], ["expense", "budget"])
        self.assertEqual(out[0]["saved"], 7)
        self.assertEqual(out[0]["kept"], "60%")
        self.assertEqual(out[1]["kept"], "0%")

    def test_no_prepared_leaves_share_empty(self):
        out = ten_drafts([{"value": "plan:saved", "count": "1"}])
        self.assertEqual(out[0]["kept"], "")


if __name__ == "__main__":
    unittest.main()

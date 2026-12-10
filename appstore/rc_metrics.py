#!/usr/bin/env python3
"""Tenra's numbers from RevenueCat's charts (REST API v2, Charts & Metrics).

Reads the overview (MRR, revenue, active subscriptions and trials), revenue for the period and
a set of charts (new trials, new customers, active subscriptions, MRR, revenue, conversion,
churn) with the key in REVENUECAT_METRICS_KEY: a v2 secret key with read-only access to
Charts & Metrics (charts_metrics:overview:read, charts_metrics:charts:read). Read only, writes
nothing.

Revenue is money, and the repository's Actions logs are public, so in GitHub Actions the script
refuses to run unless its output is sealed (.github/workflows/revenuecat.yml, command metrics,
field seal_to; appstore/seal.py). Run elsewhere, it prints to stdout.

    python3 appstore/rc_metrics.py --days 14 [--resolution day|week|month] [--charts trials_new,mrr]
        [--segment country] [--json]
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.revenuecat.com/v2"
PROJECT = os.environ.get("REVENUECAT_PROJECT_ID", "proj3c40e272")
DEFAULT_CHARTS = [
    "trials_new", "customers_new", "actives", "actives_new", "mrr", "revenue",
    "trial_conversion_rate", "conversion_to_paying", "churn",
]
# RevenueCat allows 25 calls a minute on Charts & Metrics.
PAUSE_S = 2.6


class ApiError(Exception):
    pass


def call(key: str, path: str, params: dict | None = None) -> dict:
    query = "?" + urllib.parse.urlencode({k: v for k, v in (params or {}).items() if v is not None}) if params else ""
    req = urllib.request.Request(API + path + query, headers={
        "Authorization": f"Bearer {key}", "Accept": "application/json"})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return json.load(resp)
        except urllib.error.HTTPError as err:
            body = err.read().decode("utf-8", "replace")[:500]
            if err.code == 429 and attempt < 3:
                time.sleep(20)
                continue
            raise ApiError(f"{err.code} on {path}: {body}") from None
    raise ApiError(f"{path}: rate limited")


def fmt(v) -> str:
    if isinstance(v, float):
        return f"{v:,.2f}".rstrip("0").rstrip(".") if v % 1 else f"{v:,.0f}"
    return str(v)


def day(ts) -> str:
    if isinstance(ts, (int, float)):
        # RevenueCat gives seconds (or milliseconds on some charts).
        ts = ts / 1000 if ts > 10**11 else ts
        return dt.datetime.fromtimestamp(ts, dt.timezone.utc).date().isoformat()
    return str(ts)


def print_chart(name: str, data: dict) -> None:
    print(f"\n## {data.get('display_name') or name} ({name})")
    if data.get("description"):
        print(data["description"])
    measures = [m.get("display_name", f"m{i}") for i, m in enumerate(data.get("measures") or [])]
    segments = [s.get("display_name", f"s{i}") for i, s in enumerate(data.get("segments") or [])]
    values = data.get("values") or []
    rows: dict = {}
    for v in values:
        if not isinstance(v, dict):
            continue
        key = day(v.get("cohort", v.get("date", "")))
        m = v.get("measure", 0)
        label = measures[m] if isinstance(m, int) and m < len(measures) else str(m)
        if "segment" in v and isinstance(v["segment"], int) and v["segment"] < len(segments):
            label = f"{segments[v['segment']]} · {label}"
        rows.setdefault(key, {})[label] = v.get("value")
        if v.get("incomplete"):
            rows[key]["(неполный)"] = "да"
    cols: list[str] = []
    for r in rows.values():
        for c in r:
            if c not in cols:
                cols.append(c)
    if rows:
        print("| период | " + " | ".join(cols) + " |")
        print("|---" * (len(cols) + 1) + "|")
        for k in sorted(rows):
            print(f"| {k} | " + " | ".join(fmt(rows[k].get(c, "")) for c in cols) + " |")
    if data.get("summary"):
        print("итог:", json.dumps(data["summary"], ensure_ascii=False))
    if data.get("unsupported_params"):
        print("не поддержано:", json.dumps(data["unsupported_params"], ensure_ascii=False))


def resolution_id(key: str, chart: str, wanted: str, cache: dict) -> str | None:
    if chart in cache:
        return cache[chart]
    opts = call(key, f"/projects/{PROJECT}/charts/{chart}/options")
    time.sleep(PAUSE_S)
    rid = None
    for r in opts.get("resolutions") or []:
        if wanted in str(r.get("display_name", "")).lower() or wanted == str(r.get("id")):
            rid = str(r["id"])
            break
    cache[chart] = rid
    return rid


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--days", type=int, default=14, help="period ending yesterday (UTC)")
    ap.add_argument("--start", help="first day, YYYY-MM-DD (instead of --days)")
    ap.add_argument("--end", help="last day, YYYY-MM-DD (default yesterday)")
    ap.add_argument("--resolution", default="day", help="day, week or month")
    ap.add_argument("--charts", default=",".join(DEFAULT_CHARTS))
    ap.add_argument("--segment", help="segment id, e.g. country (charts that allow it)")
    ap.add_argument("--filters", help='JSON, e.g. [{"name":"country","values":["KZ"]}]')
    ap.add_argument("--currency", default="USD")
    ap.add_argument("--json", action="store_true", help="also print each answer as JSON")
    a = ap.parse_args()

    if os.environ.get("GITHUB_ACTIONS") == "true":
        print("::error::rc_metrics.py shows revenue: in Actions it runs only sealed (seal_to).", file=sys.stderr)
        return 2
    key = os.environ.get("REVENUECAT_METRICS_KEY", "").strip()
    if not key:
        print("REVENUECAT_METRICS_KEY is not set (a RevenueCat v2 secret key, Charts & Metrics read only).", file=sys.stderr)
        return 2

    end = dt.date.fromisoformat(a.end) if a.end else dt.datetime.now(dt.timezone.utc).date() - dt.timedelta(days=1)
    start = dt.date.fromisoformat(a.start) if a.start else end - dt.timedelta(days=a.days - 1)
    print(f"# RevenueCat, проект {PROJECT}, {start} – {end} (UTC), снято {dt.datetime.now(dt.timezone.utc):%Y-%m-%d %H:%M} UTC")

    failed = 0
    try:
        ov = call(key, f"/projects/{PROJECT}/metrics/overview", {"currency": a.currency})
        print("\n## Обзор (сейчас)")
        for m in ov.get("metrics") or []:
            print(f"- {m.get('name')}: {fmt(m.get('value'))} {m.get('unit') or ''} ({m.get('period') or ''})".rstrip())
        if a.json:
            print(json.dumps(ov, ensure_ascii=False))
    except ApiError as err:
        failed += 1
        print(f"\nОбзор: {err}")
    time.sleep(PAUSE_S)
    for rtype in ("revenue", "proceeds"):
        try:
            rv = call(key, f"/projects/{PROJECT}/metrics/revenue", {
                "start_date": start.isoformat(), "end_date": end.isoformat(),
                "currency": a.currency, "revenue_type": rtype})
            print(f"- {rtype} за период: {fmt(rv.get('value'))} {rv.get('currency', a.currency)}")
        except ApiError as err:
            failed += 1
            print(f"- {rtype}: {err}")
        time.sleep(PAUSE_S)

    res_cache: dict = {}
    for chart in [c.strip() for c in a.charts.split(",") if c.strip()]:
        try:
            rid = resolution_id(key, chart, a.resolution, res_cache)
            data = call(key, f"/projects/{PROJECT}/charts/{chart}", {
                "start_date": start.isoformat(), "end_date": end.isoformat(),
                "resolution": rid, "currency": a.currency,
                "segment": a.segment, "filters": a.filters})
            print_chart(chart, data)
            if a.json:
                print(json.dumps(data, ensure_ascii=False))
        except ApiError as err:
            failed += 1
            print(f"\n## {chart}: {err}")
        time.sleep(PAUSE_S)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())

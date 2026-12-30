#!/usr/bin/env python3
"""Offline tests of push-metadata in appstore/asc.py: python3 -I appstore/test_asc.py

No network and no key: get_all and send are replaced by a fake App Store Connect.
"""

import contextlib
import importlib.util
import io
import json
import unittest
from pathlib import Path
from unittest import mock

spec = importlib.util.spec_from_file_location("asc", Path(__file__).resolve().with_name("asc.py"))
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)

OLD, NEW = "https://dkicekeeper.github.io/Tenra/", "https://dklapps.github.io/Tenra/"
POLICY = NEW + "privacy-policy.html"
CONFIG = {"version": "9.9", "privacyPolicyUrl": POLICY, "locales": {
    "en-US": {"subtitle": "New", "descriptionReplace": [["Data here.", "Records here."], [" Pay once.", ""]]},
    "ru": {},
    "en-GB": {"copyFrom": "ru", "name": "Tenra UK"},
}}


def app_store(state: str = "PREPARE_FOR_SUBMISSION"):
    def item(kind, number, **attributes):
        return {"id": f"{kind}-{number}", "type": kind, "attributes": attributes}
    answers = {
        "/v1/apps/1/appInfos": [item("info", 1, state=state)],
        "/v1/appInfos/info-1/appInfoLocalizations": [
            item("infoloc", 1, locale="en-US", name="Tenra", subtitle="Old", privacyPolicyUrl=OLD + "privacy-policy.html"),
            item("infoloc", 2, locale="ru", name="Тенра", privacyPolicyUrl=POLICY)],
        "/v1/apps/1/appStoreVersions": [item("version", 1, appVersionState=state)],
        "/v1/appStoreVersions/version-1/appStoreVersionLocalizations": [
            item("loc", 1, locale="en-US", description="Data here. Pro. Pay once.",
                 supportUrl=OLD + "support.html", marketingUrl=NEW),
            item("loc", 2, locale="ru", description="Текст", supportUrl=OLD + "support.html#ru")],
    }
    return lambda path, params=None, pages=10: (answers[path], [])


class PushMetadata(unittest.TestCase):
    def run_it(self, apply: bool, state: str = "PREPARE_FOR_SUBMISSION"):
        sent, out = [], io.StringIO()
        with mock.patch.object(asc, "get_all", app_store(state)), \
                mock.patch.object(asc, "send", lambda method, path, body: sent.append((method, path, body["data"]["attributes"]))), \
                mock.patch.object(asc, "metadata_config", lambda: CONFIG), \
                mock.patch.dict(asc.os.environ, {}, clear=True), contextlib.redirect_stdout(out):
            asc.push_metadata("1", apply)
        return sent, out.getvalue()

    def test_dry_run_shows_the_addresses_and_writes_nothing(self):
        sent, out = self.run_it(apply=False)
        self.assertEqual(sent, [])
        self.assertIn(f"| en-US | privacyPolicyUrl | {OLD}privacy-policy.html | {POLICY} |", out)
        self.assertNotIn("| ru | privacyPolicyUrl", out)
        self.assertIn(f"| en-US | supportUrl | {OLD}support.html | {NEW}support.html |", out)
        self.assertIn(f"| en-US | {OLD}support.html | {NEW} |", out)

    def test_apply_sets_the_policy_and_moves_the_old_host(self):
        sent, _ = self.run_it(apply=True)
        self.assertIn(("PATCH", "/v1/appInfoLocalizations/infoloc-1", {"subtitle": "New", "privacyPolicyUrl": POLICY}), sent)
        self.assertIn(("PATCH", "/v1/appStoreVersionLocalizations/loc-1",
                       {"description": "Records here. Pro.", "supportUrl": NEW + "support.html"}), sent)
        self.assertIn(("PATCH", "/v1/appStoreVersionLocalizations/loc-2", {"supportUrl": NEW + "support.html#ru"}), sent)

    def test_a_new_locale_takes_the_new_addresses(self):
        sent, _ = self.run_it(apply=True)
        self.assertIn(("POST", "/v1/appInfoLocalizations",
                       {"locale": "en-GB", "name": "Tenra UK", "privacyPolicyUrl": POLICY}), sent)
        self.assertIn(("POST", "/v1/appStoreVersionLocalizations",
                       {"locale": "en-GB", "description": "Текст", "supportUrl": NEW + "support.html#ru"}), sent)

    def test_a_released_version_is_left_alone(self):
        sent, out = self.run_it(apply=True, state="READY_FOR_SALE")
        self.assertEqual(sent, [])
        self.assertIn("needs a version in preparation", out)


class Texts(unittest.TestCase):
    def test_another_host_stays(self):
        for address in (None, "", "https://example.com/dkicekeeper.github.io", NEW):
            self.assertEqual(asc.on_the_new_host(address), address)

    def test_the_file_names_the_policy_on_the_new_host(self):
        config = json.loads(asc.METADATA.read_text(encoding="utf-8"))
        self.assertEqual(config["privacyPolicyUrl"], POLICY)


if __name__ == "__main__":
    unittest.main()

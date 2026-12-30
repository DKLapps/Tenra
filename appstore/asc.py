#!/usr/bin/env python3
"""Tenra in App Store Connect, through the App Store Connect API.

    python3 appstore/asc.py status                  versions, latest builds, in-app products
    python3 appstore/asc.py builds [--limit 15]     builds with processing and TestFlight state
    python3 appstore/asc.py wait-build --build N [--version 1.5] [--wait 40]
                                                    wait until build N of that version is processed
    python3 appstore/asc.py prepare-version --version 1.5 [--build N] [--wait 30]
                                                    create the version, What's New from
                                                    docs/release-notes.md, select build N (no submit)
    python3 appstore/asc.py keywords [--locale ru,en-US]
                                                    the app's keywords (custom pages link to them)
    python3 appstore/asc.py metadata [--version 1.7] [--descriptions]
                                                    per locale: name, subtitle, promotional text,
                                                    description and keyword lengths, and the primary
                                                    language (what a storefront without its own
                                                    language falls back to); keywords themselves only
                                                    outside Actions; --descriptions prints the
                                                    descriptions whole
    python3 appstore/asc.py push-metadata [--apply] the texts in appstore/metadata.json: name and
                                                    subtitle (a version in preparation), promotional
                                                    text, keywords, description, the address of the
                                                    privacy policy; moves the support and marketing
                                                    addresses off the site's old host; creates a
                                                    missing locale from its `copyFrom`. Without
                                                    --apply it only shows what would change
    python3 appstore/asc.py certificates [--revoke-development [--keep 1] [--apply]]
                                                    the team's signing certificates. Every TestFlight
                                                    run on a fresh runner has Xcode create a
                                                    development certificate; at the account's limit
                                                    the archive stops ("maximum number of
                                                    certificates"). --revoke-development revokes the
                                                    development ones the API key created ("Created
                                                    via API") but the newest --keep, never a person's
                                                    own or a distribution one; without --apply it
                                                    only lists
    python3 appstore/asc.py custom-pages            custom product pages and their review state
    python3 appstore/asc.py review-submissions      the latest review submissions, their items and
                                                    states; the creative images by state
    python3 appstore/asc.py push-custom-pages [--submit]
                                                    create/update the pages in product-pages.json
    python3 appstore/asc.py push-experiment [--submit | --start | --stop]
                                                    the product page test in product-pages.json
                                                    (--stop ends a running test: a new app version
                                                    does not end it)
    python3 appstore/asc.py age-rating [--apply]    the age rating answers; --apply sets Tenra's
                                                    (needs a version in preparation)
    python3 appstore/asc.py push-version-screenshots --version 1.6 [--locale ru,en-US]
                                                    the version's own 6.9" screenshots, the frames
                                                    of `defaultOrder` in screenshot_captions.json
                                                    (en-GB takes kk's: `screenshotsFrom` in
                                                    metadata.json)
    python3 appstore/asc.py store-pages [--version 1.6]
                                                    what each storefront page shows: the version's
                                                    screenshots per locale against screenshots/final,
                                                    the page tests, the custom pages' languages
    python3 appstore/asc.py push-creatives [--version 1.6] [--locale ru,en-US] [--pages] [--submit]
                                                    the iOS 27 header and search art from
                                                    screenshots/art/<locale>/ on the version (the
                                                    live one by default) and, with --pages, on the
                                                    custom pages; --submit sends them for review
    python3 appstore/asc.py subscription-prices [--territory KAZ]
                                                    each subscription's price there, scheduled
                                                    changes included
    python3 appstore/asc.py push-price --product tenra.pro.annual --price 7990 [--territory KAZ]
                                   [--start YYYY-MM-DD] [--apply]
                                                    a new price (a price point of the territory)
                                                    from a date, tomorrow at the earliest and by
                                                    default; current subscribers keep theirs
                                                    (a one-time purchase: at once, no --start)
    python3 appstore/asc.py push-iap-multiple [--product tenra.pro.lifetime] [--of tenra.pro.annual]
                                   [--times 3] [--apply]
                                                    the one-time purchase in every storefront at
                                                    N times the subscription's price there (the
                                                    nearest price point), at once
    python3 appstore/asc.py push-tier [--monthly 4.99] [--annual 24.99] [--lifetime 69.99]
                                   [--territory USA,DEU] [--apply]
                                                    Tenra Pro in the high-price storefronts
                                                    (HIGH_TIER) at Apple's local equivalents of
                                                    three US prices
    python3 appstore/asc.py nominations         the featuring nominations and their state
    python3 appstore/asc.py push-nomination [--submit]
                                                    the nomination of appstore/nomination.json as a
                                                    draft in App Store Connect; --submit sends it
    python3 appstore/asc.py retention-messages  the retention messages, their versions and subscriptions
    python3 appstore/asc.py push-retention-message [--apply]
                                                    the message of appstore/retention-message.json
                                                    (shown when someone starts to cancel), its
                                                    texts and subscriptions; not submitted:
                                                    prepare-review adds it to the release
    python3 appstore/asc.py app-events          the in-app events, their state, dates and locales
    python3 appstore/asc.py push-app-event [--event NAME] [--apply] [--submit]
                                                    the events of appstore/app-events.json (or the
                                                    one whose reference name contains NAME): the
                                                    event, its schedule, texts in every locale and
                                                    the card and details art; without --apply only
                                                    shows; --submit sends it for review
    python3 appstore/asc.py iap-prices [--product tenra.pro.lifetime] [--territory KAZ,USA]
                                                    a one-time purchase's base territory, manual
                                                    prices and what the storefronts charge
    python3 appstore/asc.py release-date --version 1.7 [--on 2027-01-05T09:00+05:00 | --at-once | --manual] [--apply]
                                                    when an approved version goes out: not before
                                                    that hour, or as soon as Apple approves it
    python3 appstore/asc.py review-notes --version 1.7 [--apply]
                                                    the App Review notes from docs/release-notes.md
    python3 appstore/asc.py prepare-review --version 1.7 [--build N] [--submit]
                                                    a draft review submission with the version and
                                                    the custom pages in preparation, NOT submitted;
                                                    --submit sends it (the founder asked for it),
                                                    --build stops unless the version carries N
    python3 appstore/asc.py reviews [--limit 20]    latest customer reviews
    python3 appstore/asc.py availability            storefronts, EU trader (DSA) status
    python3 appstore/asc.py crashes [--build N]     TestFlight crash reports (no tester details)
    python3 appstore/asc.py sales [--days 7]        units and proceeds per day (private, see below)

The key comes from the environment:
    ASC_KEY_ID, ASC_ISSUER_ID   the API key's Key ID and Issuer ID;
    ASC_KEY_PATH                the AuthKey_<KeyID>.p8 file, or
    ASC_KEY_P8                  its text (BEGIN/END lines included; one line, "\\n" escapes or
                                base64 of the file are accepted too).
In GitHub Actions they come from the repository secrets (.github/workflows/asc.yml and
testflight.yml); in a Claude cloud session from the environment's variables (docs/asc.md).

Tenra's repository is public, so Actions logs are readable by anyone: `sales` refuses to run in
Actions and nothing here prints contact details, tester names or the key.

Needs PyJWT and cryptography (`pip install pyjwt cryptography`).
"""

import base64
import gzip
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

try:
    import jwt
except ImportError:
    sys.exit("Install the dependencies first: pip install pyjwt cryptography")

BUNDLE_ID = "dakacom.Tenra"
VENDOR_NUMBER = os.environ.get("ASC_VENDOR_NUMBER", "94171379")
API = "https://api.appstoreconnect.apple.com"
EU = {"AUT", "BEL", "BGR", "HRV", "CYP", "CZE", "DNK", "EST", "FIN", "FRA", "DEU", "GRC", "HUN",
      "IRL", "ITA", "LVA", "LTU", "LUX", "MLT", "NLD", "POL", "PRT", "ROU", "SVK", "SVN", "ESP", "SWE"}

_token = {"value": "", "exp": 0}


# Key and requests ---------------------------------------------------------------------------------

def private_key() -> str:
    path = os.environ.get("ASC_KEY_PATH")
    if path:
        return Path(path).read_text()
    raw = os.environ.get("ASC_KEY_P8", "").strip().replace("\\n", "\n")
    if not raw:
        sys.exit("No API key: set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 or ASC_KEY_PATH (docs/asc.md).")
    if "BEGIN" not in raw:
        try:
            decoded = base64.b64decode(raw, validate=False).decode()
            if "BEGIN" in decoded:
                return decoded
        except (ValueError, UnicodeDecodeError):
            pass
        body = raw
    else:
        match = re.search(r"-----BEGIN PRIVATE KEY-----(.*?)-----END PRIVATE KEY-----", raw, re.S)
        if not match:
            return raw
        body = match.group(1)
    # A key pasted into a one-line field loses its line breaks: rebuild the PEM.
    body = "".join(body.split())
    lines = "\n".join(body[i:i + 64] for i in range(0, len(body), 64))
    return f"-----BEGIN PRIVATE KEY-----\n{lines}\n-----END PRIVATE KEY-----\n"


def token() -> str:
    now = int(time.time())
    if _token["exp"] - now < 60:
        for name in ("ASC_KEY_ID", "ASC_ISSUER_ID"):
            if not os.environ.get(name):
                sys.exit(f"No {name} in the environment (docs/asc.md).")
        _token["value"] = jwt.encode(
            {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
            private_key(),
            algorithm="ES256",
            headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
        )
        _token["exp"] = now + 1200
    return _token["value"]


class ApiError(Exception):
    def __init__(self, code: int, text: str):
        super().__init__(f"HTTP {code}: {text}")
        self.code = code


# Requests that are safe to send again after App Store Connect answers with a 5xx, times out or
# drops the connection: a POST could create a second resource, so it is never retried.
RETRIED_METHODS = ("GET", "PATCH", "DELETE")
RETRY_DELAYS = (5, 15, 45)


def request(path: str, accept: str = "application/json", method: str = "GET", body: dict | None = None) -> bytes:
    url = path if path.startswith("http") else API + path
    data = None if body is None else json.dumps(body).encode()
    attempt = 0
    while True:
        headers = {"Authorization": "Bearer " + token(), "Accept": accept}
        if data is not None:
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, method=method, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=120) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            details = error.read().decode(errors="replace")
            try:
                errors = json.loads(details).get("errors", [])
                # A review submission item refused "check associated errors" keeps the why in meta.
                associated = [f"{e.get('code', '')}: {e.get('detail', '')}"
                              for error_item in errors
                              for found in ((error_item.get("meta") or {}).get("associatedErrors") or {}).values()
                              for e in found]
                details = "; ".join(f"{e.get('title', '')}: {e.get('detail', '')}" for e in errors) or details
                if associated:
                    details += " [" + "; ".join(associated) + "]"
            except ValueError:
                pass
            if error.code >= 500 and method in RETRIED_METHODS and attempt < len(RETRY_DELAYS):
                print(f"  {method} {path.split('?')[0]}: HTTP {error.code}, retrying in {RETRY_DELAYS[attempt]} s", flush=True)
                time.sleep(RETRY_DELAYS[attempt])
                attempt += 1
                continue
            # A DELETE whose earlier attempt went through on the server despite the 5xx.
            if error.code == 404 and method == "DELETE" and attempt > 0:
                return b""
            raise ApiError(error.code, f"{method} {path.split('?')[0]}: {details[:1500]}") from None
        except (TimeoutError, ConnectionError, urllib.error.URLError) as error:
            # No HTTP status at all: a read timeout or a dropped connection.
            if method in RETRIED_METHODS and attempt < len(RETRY_DELAYS):
                print(f"  {method} {path.split('?')[0]}: {type(error).__name__}, retrying in {RETRY_DELAYS[attempt]} s", flush=True)
                time.sleep(RETRY_DELAYS[attempt])
                attempt += 1
                continue
            raise ApiError(0, f"{method} {path.split('?')[0]}: {error}") from None


def get(path: str, params: dict | None = None) -> dict:
    if params:
        path += ("&" if "?" in path else "?") + urllib.parse.urlencode(params)
    raw = request(path)
    return json.loads(raw) if raw else {}


def send(method: str, path: str, body: dict) -> dict:
    """POST or PATCH a JSON:API document; a 204 comes back as {}."""
    raw = request(path, method=method, body=body)
    return json.loads(raw) if raw else {}


def get_all(path: str, params: dict | None = None, pages: int = 10) -> tuple[list, list]:
    """Every page of a list endpoint: (data, included)."""
    data, included = [], []
    response = get(path, params)
    for _ in range(pages):
        data += response.get("data", [])
        included += response.get("included", [])
        next_url = response.get("links", {}).get("next")
        if not next_url:
            break
        response = json.loads(request(next_url))
    return data, included


def certificates(revoke_development: bool, keep: int, apply: bool) -> None:
    """The team's signing certificates, and optionally the development ones revoked.

    Xcode's automatic signing on a fresh runner creates a development certificate through the API
    key on every TestFlight run and nothing removes it: the account holds only a few, and at the
    limit the archive fails with "Your account has reached the maximum number of certificates".
    A development certificate signs nothing that ships (the export is cloud signed with the
    distribution certificate). Only the ones named "Created via API" are revoked."""
    data, _ = get_all("/v1/certificates", {"limit": 200})
    data.sort(key=lambda c: c["attributes"].get("expirationDate") or "", reverse=True)
    # Only the ones a runner made: a person's own (their name) stay, their Mac signs with them.
    development = [
        c for c in data
        if (c["attributes"].get("certificateType") or "").endswith("DEVELOPMENT")
        and (c["attributes"].get("displayName") or c["attributes"].get("name")) == "Created via API"
    ]
    doomed = {c["id"] for c in development[max(keep, 0):]} if revoke_development else set()
    rows = []
    for certificate in data:
        attributes = certificate["attributes"]
        action = ""
        if certificate["id"] in doomed:
            action = "revoked" if apply else "would be revoked"
        rows.append([
            attributes.get("certificateType"), attributes.get("displayName") or attributes.get("name"),
            (attributes.get("serialNumber") or "")[-8:], utc(attributes.get("expirationDate")), action,
        ])
    table("Signing certificates", ["Type", "Name", "Serial (end)", "Expires (UTC)", ""], rows)
    if not revoke_development:
        return
    if not apply:
        print(f"\n{len(doomed)} development certificate(s) would be revoked; add --apply to do it.")
        return
    for certificate_id in doomed:
        request(f"/v1/certificates/{certificate_id}", method="DELETE")
    print(f"\nRevoked {len(doomed)} development certificate(s), kept {min(keep, len(development))}.")


def app_id() -> str:
    apps = get("/v1/apps", {"filter[bundleId]": BUNDLE_ID})["data"]
    if not apps:
        sys.exit(f"{BUNDLE_ID} is not in App Store Connect, or the key has no access to it.")
    return apps[0]["id"]


# Output -------------------------------------------------------------------------------------------

def table(title: str, header: list[str], rows: list[list]) -> None:
    lines = ["| " + " | ".join(header) + " |", "|" + "---|" * len(header)]
    lines += ["| " + " | ".join(str(cell) for cell in row) + " |" for row in rows]
    text = f"### {title}\n\n" + ("\n".join(lines) if rows else "_none_") + "\n"
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(text + "\n")


# Commands -----------------------------------------------------------------------------------------

def utc(stamp: str | None) -> str:
    """App Store Connect's timestamps carry Apple's own offset (US Pacific): shown in UTC."""
    if not stamp:
        return ""
    try:
        return datetime.fromisoformat(stamp.replace("Z", "+00:00")).astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M")
    except ValueError:
        return stamp[:16].replace("T", " ")


def builds(app: str, limit: int = 15) -> list[dict]:
    response = get("/v1/builds", {
        "filter[app]": app, "sort": "-uploadedDate", "limit": limit,
        "include": "preReleaseVersion,buildBetaDetail",
    })
    included = {(item["type"], item["id"]): item["attributes"] for item in response.get("included", [])}
    result = []
    for build in response["data"]:
        rel, attrs = build["relationships"], build["attributes"]
        version = (rel.get("preReleaseVersion") or {}).get("data")
        beta = (rel.get("buildBetaDetail") or {}).get("data")
        beta_attrs = included.get(("buildBetaDetails", beta["id"]), {}) if beta else {}
        result.append({
            "id": build["id"],
            "number": attrs["version"],
            "version": included.get(("preReleaseVersions", version["id"]), {}).get("version", "?") if version else "?",
            "processing": "EXPIRED" if attrs.get("expired") else attrs.get("processingState", "?"),
            "uploaded": utc(attrs.get("uploadedDate")),
            "internal": beta_attrs.get("internalBuildState", "?"),
            "external": beta_attrs.get("externalBuildState", "?"),
        })
    return result


def show_builds(app: str, limit: int) -> None:
    table("Builds", ["Build", "Version", "Uploaded (UTC)", "Processing", "TestFlight internal", "External"],
          [[b["number"], b["version"], b["uploaded"], b["processing"], b["internal"], b["external"]]
           for b in builds(app, limit)])


def status(app: str) -> None:
    versions, _ = get_all(f"/v1/apps/{app}/appStoreVersions", {"limit": 10})
    versions.sort(key=lambda v: v["attributes"].get("createdDate") or "", reverse=True)
    table("App Store versions", ["Version", "Platform", "State", "Release", "Created"],
          [[v["attributes"].get("versionString"), v["attributes"].get("platform"),
            v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState"),
            v["attributes"].get("releaseType", ""), (v["attributes"].get("createdDate") or "")[:10]]
           for v in versions[:5]])
    show_builds(app, 8)

    products = []
    try:
        iaps, _ = get_all(f"/v1/apps/{app}/inAppPurchasesV2", {"limit": 50})
        products += [[p["attributes"].get("productId"), p["attributes"].get("inAppPurchaseType"),
                      p["attributes"].get("state")] for p in iaps]
    except ApiError as error:
        print(f"In-app purchases: {error}")
    try:
        groups, included = get_all(f"/v1/apps/{app}/subscriptionGroups", {"limit": 20, "include": "subscriptions"})
        products += [[s["attributes"].get("productId"), "AUTO_RENEWABLE", s["attributes"].get("state")]
                     for s in included if s["type"] == "subscriptions"]
    except ApiError as error:
        print(f"Subscriptions: {error}")
    table("In-app products", ["Product", "Type", "State"], products)


def wait_build(app: str, number: str, version: str | None, minutes: int) -> None:
    # Build numbers restart with each version (1.4 (1), 1.5 (1)), so a number alone can match an
    # old build that is long processed.
    deadline = time.time() + minutes * 60
    while True:
        build = next((b for b in builds(app, 20)
                      if b["number"] == number and (version is None or b["version"] == version)), None)
        if build and build["processing"] != "PROCESSING":
            break
        if time.time() > deadline:
            break
        print(f"Build {number}: {build['processing'] if build else 'not visible yet'}, waiting…", flush=True)
        time.sleep(60)
    show_builds(app, 6)
    if not build:
        sys.exit(f"Build {number} did not show up in App Store Connect within {minutes} min.")
    if build["processing"] == "PROCESSING":
        print(f"Build {number} is still processing; App Store Connect will email when it is done.")
    elif build["processing"] != "VALID":
        sys.exit(f"Build {number}: {build['processing']} (App Store Connect emails the reason).")


NOTES = Path(__file__).resolve().parent.parent / "docs" / "release-notes.md"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}


def release_notes(version: str, path: Path = NOTES) -> dict[str, str]:
    """What's New per ASC locale from docs/release-notes.md: each `## <locale>` heading followed by
    a fenced block. The file's title must name the version, so stale notes are never sent."""
    text = path.read_text(encoding="utf-8")
    title = text.splitlines()[0] if text else ""
    if f"Tenra {version}:" not in title:
        sys.exit(f"{path.name} is not the notes of {version} (title: {title!r}).")
    notes = {m.group(1): m.group(2).strip()
             for m in re.finditer(r"^## ([a-z]{2}(?:-[A-Z]{2})?)\n\n```\n(.*?)\n```", text, re.S | re.M)}
    if not notes:
        sys.exit(f"No `## <locale>` blocks in {path.name}.")
    for locale, note in notes.items():
        if len(note) > 4000:
            sys.exit(f"What's New for {locale} is {len(note)} characters; App Store Connect allows 4000.")
    return notes


def prepare_version(app: str, version: str, number: str | None, minutes: int) -> None:
    """Create the App Store version (released after approval) if it is missing, set What's New for
    every locale in docs/release-notes.md and select build `number` once it is processed. A version
    already in a draft review submission (prepare-review, READY_FOR_REVIEW) keeps its texts and only
    takes the new build. It never submits for review."""
    notes = release_notes(version)
    found, _ = get_all(f"/v1/apps/{app}/appStoreVersions",
                       {"filter[versionString]": version, "filter[platform]": "IOS"})
    if found:
        record = found[0]
        print(f"Version {version} already exists.")
    else:
        record = send("POST", "/v1/appStoreVersions", {"data": {
            "type": "appStoreVersions",
            "attributes": {"platform": "IOS", "versionString": version, "releaseType": "AFTER_APPROVAL"},
            "relationships": {"app": {"data": {"type": "apps", "id": app}}},
        }})["data"]
        print(f"Version {version} created (released after approval).")
    version_id = record["id"]
    state = record["attributes"].get("appVersionState") or record["attributes"].get("appStoreState")
    if state == "READY_FOR_REVIEW" and number:
        # In a draft review submission, not sent yet: the build can still change, the texts stay.
        print(f"Version {version} is in a draft review submission: What's New left as is, "
              f"only the build changes.")
        select_build(app, version_id, version, number, minutes)
        return
    if state not in EDITABLE:
        sys.exit(f"Version {version} is {state}: its metadata can't be edited now.")

    existing, _ = get_all(f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations", {"limit": 50})
    by_locale = {item["attributes"]["locale"]: item["id"] for item in existing}
    rows = []
    for locale, note in notes.items():
        if locale in by_locale:
            send("PATCH", f"/v1/appStoreVersionLocalizations/{by_locale[locale]}", {"data": {
                "type": "appStoreVersionLocalizations", "id": by_locale[locale], "attributes": {"whatsNew": note},
            }})
            rows.append([locale, "updated", len(note)])
        else:
            send("POST", "/v1/appStoreVersionLocalizations", {"data": {
                "type": "appStoreVersionLocalizations",
                "attributes": {"locale": locale, "whatsNew": note},
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}},
            }})
            rows.append([locale, "created (no description yet)", len(note)])
    rows += [[locale, "not in release-notes.md, left as is", ""] for locale in sorted(set(by_locale) - set(notes))]
    table(f"What's New, {version}", ["Locale", "Result", "Characters"], rows)

    if not number:
        return
    select_build(app, version_id, version, number, minutes)


def release_date(app: str, version: str, moment: str | None, at_once: bool, apply: bool, manual: bool = False) -> None:
    """When the version goes to the App Store once Apple approves it: `--on` a full hour with its
    offset (it waits for that hour even when approved earlier; approved later, it goes out then),
    `--at-once`, or `--manual` (it waits for "Release this version" in App Store Connect). Without any it shows what is set, without --apply what would change."""
    record = store_version(app, version)
    attributes = record["attributes"]
    print(f"Version {version} ({attributes.get('appVersionState')}): {attributes.get('releaseType')} "
          f"{attributes.get('earliestReleaseDate') or ''}".rstrip())
    if bool(moment) + at_once + manual > 1:
        sys.exit("One of --on, --at-once and --manual.")
    if moment:
        when = datetime.fromisoformat(moment)
        if when.tzinfo is None or when.minute or when.second:
            sys.exit("--on takes a full hour with an offset, e.g. 2027-01-05T09:00+05:00.")
        if when <= datetime.now(timezone.utc):
            sys.exit(f"{moment} has passed.")
        wanted = {"releaseType": "SCHEDULED", "earliestReleaseDate": when.isoformat(timespec="seconds")}
    elif at_once:
        wanted = {"releaseType": "AFTER_APPROVAL", "earliestReleaseDate": None}
    elif manual:
        wanted = {"releaseType": "MANUAL", "earliestReleaseDate": None}
    else:
        return
    print(f"Wanted: {wanted['releaseType']} {wanted['earliestReleaseDate'] or ''}".rstrip())
    if not apply:
        print("Nothing changed: add --apply.")
        return
    changed = send("PATCH", f"/v1/appStoreVersions/{record['id']}", {"data": {
        "type": "appStoreVersions", "id": record["id"], "attributes": wanted}})["data"]["attributes"]
    print(f"Set: {changed.get('releaseType')} {changed.get('earliestReleaseDate') or ''}".rstrip())


def select_build(app: str, version_id: str, version: str, number: str, minutes: int) -> None:
    """Select build `number` of `version` for the App Store version once it is processed."""
    deadline = time.time() + minutes * 60
    while True:
        build = next((b for b in builds(app, 20) if b["number"] == number and b["version"] == version), None)
        if (build and build["processing"] != "PROCESSING") or time.time() > deadline:
            break
        print(f"Build {number}: {build['processing'] if build else 'not visible yet'}, waiting…", flush=True)
        time.sleep(60)
    if not build or build["processing"] != "VALID":
        sys.exit(f"Build {number} of {version}: {build['processing'] if build else 'not in App Store Connect yet'}; "
                 "run prepare-version again once it is processed.")
    send("PATCH", f"/v1/appStoreVersions/{version_id}/relationships/build",
         {"data": {"type": "builds", "id": build["id"]}})
    print(f"Build {number} selected for version {version}. Submitting for review stays with the founder.")


# Product pages: custom product pages and product page optimization ---------------------------------

ROOT = Path(__file__).resolve().parent.parent
PAGES = Path(__file__).resolve().parent / "product-pages.json"
IPHONE = "APP_IPHONE_67"   # the 6.9" set (1320 x 2868), the only size Tenra uploads
CPP_EDITABLE = {"PREPARE_FOR_SUBMISSION", "REJECTED"}
# A page version in a draft review submission (prepare-review) is not sent yet: art still goes on it.
CPP_IN_DRAFT = CPP_EDITABLE | {"READY_FOR_REVIEW"}


def page_config() -> dict:
    return json.loads(PAGES.read_text(encoding="utf-8"))


def frame_files(config: dict, frames: list[str], locale: str) -> list[Path]:
    """The composed screenshots (screenshots/final/<locale>/<stem>.png) for `frames`, in order."""
    paths = [ROOT / "screenshots" / "final" / locale / f"{config['frames'][frame]}.png" for frame in frames]
    missing = [str(path.relative_to(ROOT)) for path in paths if not path.exists()]
    if missing:
        sys.exit("Missing screenshots: " + ", ".join(missing))
    return paths


def screenshot_set(owner: str, owner_id: str) -> str:
    """The 6.9" screenshot set of a custom page or treatment localization, created when missing.
    `owner` is the relationship name: appCustomProductPageLocalization or
    appStoreVersionExperimentTreatmentLocalization."""
    sets, _ = get_all(f"/v1/{owner}s/{owner_id}/appScreenshotSets", {"limit": 50})
    for item in sets:
        if item["attributes"].get("screenshotDisplayType") == IPHONE:
            return item["id"]
    return send("POST", "/v1/appScreenshotSets", {"data": {
        "type": "appScreenshotSets",
        "attributes": {"screenshotDisplayType": IPHONE},
        "relationships": {owner: {"data": {"type": owner + "s", "id": owner_id}}},
    }})["data"]["id"]


def settled_screenshots(set_id: str) -> list[dict]:
    """The set's screenshots once its contents stop changing. A new treatment or page
    localization gets a copy of the default page's screenshots a few seconds after it is
    created: listing too early saw an empty set, and the copy then overfilled it."""
    previous = None
    for _ in range(10):
        shots, _ = get_all(f"/v1/appScreenshotSets/{set_id}/appScreenshots", {"limit": 50})
        ids = [shot["id"] for shot in shots]
        if ids == previous:
            return shots
        previous = ids
        time.sleep(3)
    return shots


def put_screenshots(set_id: str, files: list[Path]) -> str:
    """Make the set hold exactly `files`, in order. Skips the upload when it already does."""
    wanted = [hashlib.md5(path.read_bytes()).hexdigest() for path in files]
    existing = settled_screenshots(set_id)
    if [shot["attributes"].get("sourceFileChecksum") for shot in existing] == wanted:
        return "unchanged"
    for shot in existing:
        request(f"/v1/appScreenshots/{shot['id']}", method="DELETE")
    ids = []
    for path, checksum in zip(files, wanted):
        data = path.read_bytes()
        body = {"data": {
            "type": "appScreenshots",
            "attributes": {"fileName": path.name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}},
        }}
        try:
            shot = send("POST", "/v1/appScreenshots", body)["data"]
        except ApiError as error:
            # 409: the default page's copy arrived after all. 5xx: the reservation may or may not
            # exist. Either way keep only this run's uploads, then reserve again.
            if error.code != 409 and error.code < 500:
                raise
            if error.code >= 500:
                print(f"  POST {path.name}: HTTP {error.code}, clearing the set's strays and retrying", flush=True)
                time.sleep(RETRY_DELAYS[0])
            for other in settled_screenshots(set_id):
                if other["id"] not in ids:
                    request(f"/v1/appScreenshots/{other['id']}", method="DELETE")
            shot = send("POST", "/v1/appScreenshots", body)["data"]
        for operation in shot["attributes"]["uploadOperations"]:
            # Presigned upload URLs: no App Store Connect token.
            chunk = data[operation["offset"]:operation["offset"] + operation["length"]]
            headers = {header["name"]: header["value"] for header in operation.get("requestHeaders") or []}
            upload = urllib.request.Request(operation["url"], data=chunk, method=operation["method"], headers=headers)
            try:
                with urllib.request.urlopen(upload, timeout=120):
                    pass
            except urllib.error.HTTPError as error:
                raise ApiError(error.code, f"upload of {path.name} failed") from None
        send("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {
            "type": "appScreenshots", "id": shot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": checksum},
        }})
        ids.append(shot["id"])
    send("PATCH", f"/v1/appScreenshotSets/{set_id}/relationships/appScreenshots",
         {"data": [{"type": "appScreenshots", "id": shot_id} for shot_id in ids]})
    return f"{len(ids)} uploaded"


def keywords(app: str, locale: str) -> None:
    items, _ = get_all(f"/v1/apps/{app}/searchKeywords",
                       {"filter[platform]": "IOS", "filter[locale]": locale, "limit": 200})
    table(f"App keywords, {locale}", ["Keyword id"], [[item["id"]] for item in items])


def link_keywords(app: str, localization_id: str, locale: str, wanted: list[str]) -> str:
    """Link the custom page localization to the app keywords named in `wanted` (case-insensitive);
    unlink the others. Keywords that are not in the app's keyword list are reported, not added."""
    available, _ = get_all(f"/v1/apps/{app}/searchKeywords",
                           {"filter[platform]": "IOS", "filter[locale]": locale, "limit": 200})
    by_text = {item["id"].casefold(): item["id"] for item in available}
    ids = [by_text[word.casefold()] for word in wanted if word.casefold() in by_text]
    unknown = [word for word in wanted if word.casefold() not in by_text]
    path = f"/v1/appCustomProductPageLocalizations/{localization_id}/relationships/searchKeywords"
    linked, _ = get_all(path, {"limit": 200})
    stale = [{"type": "appKeywords", "id": item["id"]} for item in linked if item["id"] not in ids]
    if stale:
        request(path, method="DELETE", body={"data": stale})
    if ids:
        send("POST", path, {"data": [{"type": "appKeywords", "id": keyword} for keyword in ids]})
    return f"{len(ids)} linked" + (f"; not app keywords: {', '.join(unknown)}" if unknown else "")


def submit_for_review(app: str, items: list[tuple[str, str]], lenient: set[str] = frozenset(),
                      submit: bool = True) -> None:
    """Add (relationship, id) items to the open review submission, or a new one, and submit it.
    An item of a `lenient` relationship that App Store Connect refuses is reported, not fatal.
    With `submit` False the submission stays a draft: the founder sends it from App Store Connect."""
    open_ones, _ = get_all("/v1/reviewSubmissions",
                           {"filter[app]": app, "filter[platform]": "IOS", "filter[state]": "READY_FOR_REVIEW"})
    submission = open_ones[0] if open_ones else send("POST", "/v1/reviewSubmissions", {"data": {
        "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}},
    }})["data"]
    types = {"appStoreVersion": "appStoreVersions",
             "appCustomProductPageVersion": "appCustomProductPageVersions",
             "retentionMessageVersion": "retentionMessageVersions",
             "appEvent": "appEvents",
             "appStoreVersionExperimentV2": "appStoreVersionExperiments",
             "appAssetLibraryImage": "appAssetLibraryImages"}
    added = 0
    for relationship, item_id in items:
        try:
            send("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": submission["id"]}},
                relationship: {"data": {"type": types[relationship], "id": item_id}},
            }}})
            added += 1
        except ApiError as error:
            # A 409 is also App Store Connect refusing the item: only "already" means it is in.
            if error.code == 409 and "already" in str(error).lower():
                added += 1
            elif relationship in lenient:
                print(f"  {relationship} {item_id}: not added ({error})", flush=True)
            else:
                raise
    if not added:
        sys.exit("App Store Connect took none of the items: nothing submitted.")
    if not submit:
        print(f"Draft review submission: {added} of {len(items)} item(s) in it, not submitted. "
              "Send it from App Store Connect (Distribution, the draft submission, Submit for Review).")
        return
    send("PATCH", f"/v1/reviewSubmissions/{submission['id']}", {"data": {
        "type": "reviewSubmissions", "id": submission["id"], "attributes": {"submitted": True},
    }})
    print(f"Submitted for review: {added} of {len(items)} item(s).")


def custom_pages(app: str) -> None:
    pages, _ = get_all(f"/v1/apps/{app}/appCustomProductPages", {"limit": 50})
    rows = []
    for page in pages:
        versions, _ = get_all(f"/v1/appCustomProductPages/{page['id']}/appCustomProductPageVersions", {"limit": 10})
        states = ", ".join(v["attributes"].get("state", "?") for v in versions)
        rows.append([page["attributes"].get("name"), page["attributes"].get("visible"), states,
                     page["attributes"].get("url") or ""])
    table("Custom product pages", ["Name", "Visible", "Versions", "URL"], rows)


def review_submissions(app: str) -> None:
    """The latest review submissions with their items by kind and state, and our creative
    images in the asset library by state. Read only."""
    found, _ = get_all("/v1/reviewSubmissions", {"filter[app]": app, "filter[platform]": "IOS", "limit": 10}, pages=1)
    found.sort(key=lambda r: r["attributes"].get("submittedDate") or "9999", reverse=True)
    rows = []
    for submission in found[:6]:
        items, _ = get_all(f"/v1/reviewSubmissions/{submission['id']}/items", {
            "limit": 200, "include": "appStoreVersion,appCustomProductPageVersion,appStoreVersionExperimentV2,appAssetLibraryImage"})
        kinds: dict[str, int] = {}
        for item in items:
            kind = next((name for name, value in (item.get("relationships") or {}).items()
                         if (value or {}).get("data")), "item")
            key = f"{kind} {item['attributes'].get('state')}"
            kinds[key] = kinds.get(key, 0) + 1
        rows.append([submission["id"][:8], submission["attributes"].get("state"),
                     utc(submission["attributes"].get("submittedDate")),
                     "; ".join(f"{count} {key}" for key, count in sorted(kinds.items())) or "-"])
    table("Review submissions", ["Id", "State", "Submitted", "Items"], rows)

    library = get(f"/v1/apps/{app}/assetLibrary")["data"]["id"]
    images, _ = get_all(f"/v1/appAssetLibraries/{library}/images", {"limit": 200})
    states: dict[str, int] = {}
    for image in images:
        if (image["attributes"].get("referenceName") or "").startswith("tenra-"):
            state = image["attributes"].get("state")
            states[state] = states.get(state, 0) + 1
    table("Creative images in the asset library", ["State", "Images"], [[k, v] for k, v in sorted(states.items())])


def editable_cpp_version(page_id: str) -> dict:
    versions, _ = get_all(f"/v1/appCustomProductPages/{page_id}/appCustomProductPageVersions", {"limit": 10})
    for version in versions:
        if version["attributes"].get("state") in CPP_EDITABLE:
            return version
    return send("POST", "/v1/appCustomProductPageVersions", {"data": {
        "type": "appCustomProductPageVersions",
        "relationships": {"appCustomProductPage": {"data": {"type": "appCustomProductPages", "id": page_id}}},
    }})["data"]


def push_custom_pages(app: str, submit: bool) -> None:
    """Create or update every custom product page in appstore/product-pages.json: promotional text,
    screenshots and keywords per locale. With submit, sends the edited versions for review.
    A locale that shows another one's frames (en-GB: kk's, `screenshot_source`) is added after
    the page exists, and one App Store Connect refuses (a language the app does not have yet) is
    reported, not fatal."""
    config = page_config()
    files = {(page["name"], locale): frame_files(config, page["frames"], screenshot_source(locale))
             for page in config["customPages"] for locale in page["locales"]}
    existing, _ = get_all(f"/v1/apps/{app}/appCustomProductPages", {"limit": 50})
    by_name = {page["attributes"]["name"]: page for page in existing}
    rows, ready = [], []
    for page in config["customPages"]:
        record = by_name.get(page["name"])
        own = [locale for locale in page["locales"] if screenshot_source(locale) == locale]
        if not record:
            record = send("POST", "/v1/appCustomProductPages", {
                "data": {
                    "type": "appCustomProductPages",
                    "attributes": {"name": page["name"]},
                    "relationships": {
                        "app": {"data": {"type": "apps", "id": app}},
                        "appCustomProductPageVersions": {"data": [{"type": "appCustomProductPageVersions", "id": "${version}"}]},
                    },
                },
                "included": [
                    {"type": "appCustomProductPageVersions", "id": "${version}", "relationships": {
                        "appCustomProductPageLocalizations": {"data": [
                            {"type": "appCustomProductPageLocalizations", "id": "${" + locale + "}"}
                            for locale in own]},
                    }},
                    *[{"type": "appCustomProductPageLocalizations", "id": "${" + locale + "}",
                       "attributes": {"locale": locale, "promotionalText": page["locales"][locale]["promotionalText"]}}
                      for locale in own],
                ],
            })["data"]
        version = editable_cpp_version(record["id"])
        localizations, _ = get_all(
            f"/v1/appCustomProductPageVersions/{version['id']}/appCustomProductPageLocalizations", {"limit": 50})
        by_locale = {item["attributes"]["locale"]: item for item in localizations}
        for locale, meta in page["locales"].items():
            localization = by_locale.get(locale)
            if localization:
                send("PATCH", f"/v1/appCustomProductPageLocalizations/{localization['id']}", {"data": {
                    "type": "appCustomProductPageLocalizations", "id": localization["id"],
                    "attributes": {"promotionalText": meta["promotionalText"]},
                }})
            else:
                try:
                    localization = send("POST", "/v1/appCustomProductPageLocalizations", {"data": {
                        "type": "appCustomProductPageLocalizations",
                        "attributes": {"locale": locale, "promotionalText": meta["promotionalText"]},
                        "relationships": {"appCustomProductPageVersion": {
                            "data": {"type": "appCustomProductPageVersions", "id": version["id"]}}},
                    }})["data"]
                except ApiError as error:
                    if locale in own or error.code not in (409, 422):
                        raise
                    rows.append([page["name"], locale, f"not added: {error}", ""])
                    continue
            shots = put_screenshots(screenshot_set("appCustomProductPageLocalization", localization["id"]),
                                    files[(page["name"], locale)])
            words = link_keywords(app, localization["id"], locale, meta.get("keywords", []))
            rows.append([page["name"], locale, shots, words])
        ready.append(("appCustomProductPageVersion", version["id"]))
    table("Custom product pages pushed", ["Page", "Locale", "Screenshots", "Keywords"], rows)
    if submit:
        submit_for_review(app, ready)


def push_experiment(app: str, submit: bool, start: bool, stop: bool = False) -> None:
    """Create or update the product page optimization test in appstore/product-pages.json; with
    submit, send it for review; with start, start it once App Review has approved it; with stop,
    end it (every visitor then sees the default page)."""
    config = page_config()
    test = config["experiment"]
    # Every composed locale but kk, which App Store Connect does not have (`screenshots_only`).
    locales = sorted(path.name for path in (ROOT / "screenshots" / "final").iterdir()
                     if path.is_dir() and path.name not in screenshots_only())
    files = {(treatment["name"], locale): frame_files(config, treatment["frames"], locale)
             for treatment in test["treatments"] for locale in locales}
    existing, _ = get_all(f"/v1/apps/{app}/appStoreVersionExperimentsV2", {"limit": 20})
    record = next((item for item in existing if item["attributes"].get("name") == test["name"]), None)
    if not record:
        record = send("POST", "/v2/appStoreVersionExperiments", {"data": {
            "type": "appStoreVersionExperiments",
            "attributes": {"name": test["name"], "platform": "IOS", "trafficProportion": test["trafficProportion"]},
            "relationships": {"app": {"data": {"type": "apps", "id": app}}},
        }})["data"]
        print(f"Test {test['name']!r} created, {test['trafficProportion']}% of visitors.")
    state = record["attributes"].get("state")
    if stop:
        if not record["attributes"].get("started") and state not in ("APPROVED", "ACCEPTED"):
            sys.exit(f"Test is {state}: not running.")
        updated = send("PATCH", f"/v2/appStoreVersionExperiments/{record['id']}", {"data": {
            "type": "appStoreVersionExperiments", "id": record["id"], "attributes": {"started": False}}})["data"]
        print(f"Test stopped: {updated['attributes'].get('state')}, ends {(updated['attributes'].get('endDate') or '')[:10]}.")
        return
    if start:
        if state not in ("APPROVED", "ACCEPTED"):
            sys.exit(f"Test is {state}: it starts after App Review approves it.")
        try:
            send("PATCH", f"/v2/appStoreVersionExperiments/{record['id']}", {"data": {
                "type": "appStoreVersionExperiments", "id": record["id"], "attributes": {"started": True}}})
        except ApiError as error:
            # An approved test can already be running (started in App Store Connect).
            if error.code == 409 and "already running" in str(error):
                print("Test is already running.")
                return
            raise
        print("Test started.")
        return
    if state not in CPP_EDITABLE:
        sys.exit(f"Test is {state}: its treatments can't be edited now.")
    treatments, _ = get_all(f"/v2/appStoreVersionExperiments/{record['id']}/appStoreVersionExperimentTreatments", {"limit": 10})
    by_name = {item["attributes"].get("name"): item for item in treatments}
    rows = []
    for treatment in test["treatments"]:
        item = by_name.get(treatment["name"]) or send("POST", "/v1/appStoreVersionExperimentTreatments", {"data": {
            "type": "appStoreVersionExperimentTreatments", "attributes": {"name": treatment["name"]},
            "relationships": {"appStoreVersionExperimentV2": {"data": {"type": "appStoreVersionExperiments", "id": record["id"]}}},
        }})["data"]
        localizations, _ = get_all(
            f"/v1/appStoreVersionExperimentTreatments/{item['id']}/appStoreVersionExperimentTreatmentLocalizations", {"limit": 50})
        by_locale = {loc["attributes"]["locale"]: loc for loc in localizations}
        for locale in locales:
            localization = by_locale.get(locale) or send("POST", "/v1/appStoreVersionExperimentTreatmentLocalizations", {"data": {
                "type": "appStoreVersionExperimentTreatmentLocalizations", "attributes": {"locale": locale},
                "relationships": {"appStoreVersionExperimentTreatment": {
                    "data": {"type": "appStoreVersionExperimentTreatments", "id": item["id"]}}},
            }})["data"]
            shots = put_screenshots(screenshot_set("appStoreVersionExperimentTreatmentLocalization", localization["id"]),
                                    files[(treatment["name"], locale)])
            rows.append([treatment["name"], locale, shots])
    table(f"Test {test['name']!r}", ["Treatment", "Locale", "Screenshots"], rows)
    if submit:
        submit_for_review(app, [("appStoreVersionExperimentV2", record["id"])])


# Age rating -------------------------------------------------------------------------------------

# Tenra's answers to the age rating questionnaire (App Information → Age Rating): a money tracker
# whose AI assistant talks to the person only. No chat between people, nothing shared with others,
# no ads, no web browsing, no health or medical topics, no gambling. Apple's App Privacy answers
# are not in the API: they stay in the web form (docs/release-notes.md).
AGE_RATING = {
    "alcoholTobaccoOrDrugUseOrReferences": "NONE", "contests": "NONE", "gamblingSimulated": "NONE",
    "gunsOrOtherWeapons": "NONE", "horrorOrFearThemes": "NONE", "matureOrSuggestiveThemes": "NONE",
    "medicalOrTreatmentInformation": "NONE", "profanityOrCrudeHumor": "NONE",
    "sexualContentGraphicAndNudity": "NONE", "sexualContentOrNudity": "NONE",
    "violenceCartoonOrFantasy": "NONE", "violenceRealistic": "NONE",
    "violenceRealisticProlongedGraphicOrSadistic": "NONE",
    "gambling": False, "lootBox": False, "unrestrictedWebAccess": False,
    "messagingAndChat": False, "userGeneratedContent": False, "advertising": False,
    "healthOrWellnessTopics": False, "parentalControls": False, "ageAssurance": False,
    "socialMedia": False,
}
APP_INFO_EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"}


def age_rating(app: str, apply: bool) -> None:
    """The age rating declaration of each app info (live and in preparation) against Tenra's
    answers; with `apply`, sets them on the one in preparation."""
    infos, _ = get_all(f"/v1/apps/{app}/appInfos", {"limit": 10})
    editable = None
    for info in infos:
        state = info["attributes"].get("state") or info["attributes"].get("appStoreState")
        rating = info["attributes"].get("appStoreAgeRating")
        declaration = get(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")["data"]
        current = declaration["attributes"]
        rows = [[key, current.get(key), wanted, "" if current.get(key) == wanted else "differs"]
                for key, wanted in AGE_RATING.items()]
        table(f"App info {state} (rating {rating})", ["Question", "Now", "Tenra", ""], rows)
        if state in APP_INFO_EDITABLE:
            editable = declaration["id"]
    if not apply:
        return
    if not editable:
        sys.exit("No app info in preparation: create the version first (prepare-version).")
    send("PATCH", f"/v1/ageRatingDeclarations/{editable}", {"data": {
        "type": "ageRatingDeclarations", "id": editable, "attributes": AGE_RATING,
    }})
    print("Age rating answers set on the version in preparation.")


# Subscription prices ------------------------------------------------------------------------------

def subscriptions(app: str) -> list[dict]:
    """Every subscription of the app's subscription groups."""
    groups, _ = get_all(f"/v1/apps/{app}/subscriptionGroups", {"limit": 50})
    found = []
    for group in groups:
        items, _ = get_all(f"/v1/subscriptionGroups/{group['id']}/subscriptions", {"limit": 50})
        found += items
    return found


def current_prices(subscription_id: str, territory: str) -> list[tuple[str, str]]:
    """(start date, customer price) of a subscription in a territory, scheduled ones included."""
    prices, included = get_all(f"/v1/subscriptions/{subscription_id}/prices", {
        "filter[territory]": territory, "include": "subscriptionPricePoint", "limit": 50})
    points = {item["id"]: item["attributes"].get("customerPrice") for item in included
              if item["type"] == "subscriptionPricePoints"}
    rows = []
    for price in prices:
        point = ((price.get("relationships") or {}).get("subscriptionPricePoint") or {}).get("data") or {}
        rows.append((price["attributes"].get("startDate") or "now", points.get(point.get("id"), "?")))
    return sorted(rows)


def subscription_prices(app: str, territory: str) -> None:
    """Each subscription's price in a territory, with any change already scheduled. Read only."""
    rows = []
    for item in subscriptions(app):
        for start, price in current_prices(item["id"], territory):
            rows.append([item["attributes"].get("productId"), item["attributes"].get("state"), start, price])
    table(f"Subscription prices in {territory}", ["Product", "State", "From", "Price"], rows)


def push_price(app: str, product: str, territory: str, price: str, start: str | None, apply: bool) -> None:
    """A new price for one subscription in one territory, from `start` (YYYY-MM-DD), tomorrow by
    default: an approved subscription takes a change only with a start date, and only a future one
    (without one the API reads it as the initial price, which can't be set again; today is
    refused, the earliest is tomorrow). Current subscribers keep what they
    pay (`preserveCurrentPrice`), so a rise needs no consent. The price must be one of the
    territory's price points. Without `apply` only shows the change."""
    start = start or (date.today() + timedelta(days=1)).isoformat()
    item = next((s for s in subscriptions(app) if s["attributes"].get("productId") == product), None)
    if not item:
        sys.exit(f"No subscription {product}.")
    points, _ = get_all(f"/v1/subscriptions/{item['id']}/pricePoints",
                        {"filter[territory]": territory, "limit": 200}, pages=20)
    wanted = float(price)
    point = next((p for p in points if float(p["attributes"].get("customerPrice") or -1) == wanted), None)
    if not point:
        near = sorted(points, key=lambda p: abs(float(p["attributes"].get("customerPrice") or 0) - wanted))[:4]
        sys.exit(f"{price} is not a price point in {territory}; the nearest: "
                 + ", ".join(p["attributes"].get("customerPrice") for p in near))
    rows = [[product, territory, start_, now] for start_, now in current_prices(item["id"], territory)]
    rows.append([product, territory, start, f"{point['attributes'].get('customerPrice')} (new)"])
    table("Subscription price" + ("" if apply else " (dry run: --apply sets it)"),
          ["Product", "Territory", "From", "Price"], rows)
    if not apply:
        return
    attributes = {"preserveCurrentPrice": True, "startDate": start}
    send("POST", "/v1/subscriptionPrices", {"data": {
        "type": "subscriptionPrices",
        "attributes": attributes,
        "relationships": {
            "subscription": {"data": {"type": "subscriptions", "id": item["id"]}},
            "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": point["id"]}},
            "territory": {"data": {"type": "territories", "id": territory}},
        },
    }})
    print(f"{product} in {territory}: {price} from {start}; current subscribers keep their price.")


# One-time purchase prices -------------------------------------------------------------------------

def in_app_purchase(app: str, product: str) -> dict:
    """A one-time purchase (not a subscription) by its product id."""
    items, _ = get_all(f"/v1/apps/{app}/inAppPurchasesV2", {"limit": 50})
    item = next((i for i in items if i["attributes"].get("productId") == product), None)
    if not item:
        sys.exit(f"No in-app purchase {product}.")
    return item


def iap_schedule(purchase_id: str) -> tuple[str, list[dict]]:
    """A one-time purchase's price schedule: its base territory and its manual prices, each
    {territory, price, point, start, end}. Every other storefront follows the base territory's
    price automatically (Apple's equalization)."""
    schedule = get(f"/v2/inAppPurchases/{purchase_id}/iapPriceSchedule", {"include": "baseTerritory"})
    base = (((schedule["data"].get("relationships") or {}).get("baseTerritory") or {}).get("data") or {}).get("id", "?")
    prices, included = get_all(f"/v1/inAppPurchasePriceSchedules/{schedule['data']['id']}/manualPrices",
                               {"include": "inAppPurchasePricePoint,territory", "limit": 200})
    points = {item["id"]: item for item in included if item["type"] == "inAppPurchasePricePoints"}
    rows = []
    for price in prices:
        relationships = price.get("relationships") or {}
        point_id = ((relationships.get("inAppPurchasePricePoint") or {}).get("data") or {}).get("id")
        point = points.get(point_id) or {}
        territory = ((relationships.get("territory") or {}).get("data") or {}).get("id") \
            or ((((point.get("relationships") or {}).get("territory") or {}).get("data")) or {}).get("id", "?")
        rows.append({"territory": territory, "point": point_id,
                     "price": (point.get("attributes") or {}).get("customerPrice", "?"),
                     "start": price["attributes"].get("startDate"), "end": price["attributes"].get("endDate")})
    return base, rows


def iap_automatic_price(purchase_id: str, territory: str) -> str:
    """What a storefront without a manual price charges now: the base price, equalized."""
    prices, included = get_all(f"/v1/inAppPurchasePriceSchedules/{purchase_id}/automaticPrices",
                               {"filter[territory]": territory, "include": "inAppPurchasePricePoint", "limit": 50})
    points = {item["id"]: item["attributes"].get("customerPrice") for item in included
              if item["type"] == "inAppPurchasePricePoints"}
    today = date.today().isoformat()
    for price in prices:
        start, end = price["attributes"].get("startDate"), price["attributes"].get("endDate")
        if (not start or start <= today) and (not end or end > today):
            point = ((price.get("relationships") or {}).get("inAppPurchasePricePoint") or {}).get("data") or {}
            return points.get(point.get("id"), "?")
    return "none"


def iap_prices(app: str, product: str, territories: list[str]) -> None:
    """A one-time purchase's prices: the base territory, every manual price, and what the asked
    storefronts charge when they follow the base. Read only."""
    item = in_app_purchase(app, product)
    base, manual = iap_schedule(item["id"])
    table(f"{product}: manual prices (base territory {base})", ["Territory", "Price", "From", "Until"],
          [[row["territory"], row["price"], row["start"] or "now", row["end"] or ""] for row in manual])
    set_by_hand = {row["territory"] for row in manual}
    table(f"{product}: storefronts that follow {base}", ["Territory", "Price"],
          [[territory, iap_automatic_price(item["id"], territory)]
           for territory in territories if territory not in set_by_hand])


def push_iap_price(app: str, product: str, territory: str, price: str, apply: bool) -> None:
    """A new price for a one-time purchase in one territory, at once. The schedule is replaced
    whole, so every other manual price is sent again as it stands. When the territory is the
    base one, every storefront without a manual price follows the new price. The price must be
    one of the territory's price points. Without `apply` only shows the change."""
    item = in_app_purchase(app, product)
    base, manual = iap_schedule(item["id"])
    today = date.today().isoformat()
    kept = [row for row in manual if row["territory"] != territory and (not row["end"] or row["end"] > today)]
    if any(row["start"] and row["start"] > today for row in kept) or any(row["end"] for row in kept):
        sys.exit("Another territory has a scheduled price change: set this price in App Store Connect.")
    points, _ = get_all(f"/v2/inAppPurchases/{item['id']}/pricePoints",
                        {"filter[territory]": territory, "limit": 200}, pages=20)
    wanted = float(price)
    point = next((p for p in points if float(p["attributes"].get("customerPrice") or -1) == wanted), None)
    if not point:
        near = sorted(points, key=lambda p: abs(float(p["attributes"].get("customerPrice") or 0) - wanted))[:4]
        sys.exit(f"{price} is not a price point in {territory}; the nearest: "
                 + ", ".join(p["attributes"].get("customerPrice") for p in near))
    now = next((row["price"] for row in manual if row["territory"] == territory and not row["end"]), None) \
        or iap_automatic_price(item["id"], territory)
    follows = "every storefront without a manual price follows" if territory == base else "this storefront only"
    table("One-time purchase price" + ("" if apply else " (dry run: --apply sets it)"),
          ["Product", "Territory", "Now", "New", "Reach"],
          [[product, territory, now, point["attributes"].get("customerPrice"), follows]])
    if not apply:
        return
    entries = [(row["point"], None) for row in kept] + [(point["id"], None)]
    included = [{
        "type": "inAppPurchasePrices", "id": f"${{price{index}}}",
        "attributes": {"startDate": start},
        "relationships": {
            "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": item["id"]}},
            "inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": point_id}},
        },
    } for index, (point_id, start) in enumerate(entries)]
    send("POST", "/v1/inAppPurchasePriceSchedules", {
        "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
            "inAppPurchase": {"data": {"type": "inAppPurchases", "id": item["id"]}},
            "baseTerritory": {"data": {"type": "territories", "id": base}},
            "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": entry["id"]} for entry in included]},
        }},
        "included": included,
    })
    print(f"{product} in {territory}: {price} from now ({follows}).")


def current_subscription_prices(subscription_id: str) -> dict[str, float]:
    """What new subscribers pay today in every territory: the latest price already in force."""
    prices, included = get_all(f"/v1/subscriptions/{subscription_id}/prices", {
        "include": "subscriptionPricePoint,territory", "limit": 200}, pages=20)
    points = {item["id"]: item["attributes"].get("customerPrice") for item in included
              if item["type"] == "subscriptionPricePoints"}
    today, latest = date.today().isoformat(), {}
    for price in prices:
        relationships = price.get("relationships") or {}
        territory = ((relationships.get("territory") or {}).get("data") or {}).get("id")
        point = ((relationships.get("subscriptionPricePoint") or {}).get("data") or {}).get("id")
        start = price["attributes"].get("startDate") or ""
        if not territory or points.get(point) is None or start > today:
            continue
        if territory not in latest or start >= latest[territory][0]:
            latest[territory] = (start, float(points[point]))
    return {territory: value for territory, (_, value) in latest.items()}


def push_iap_multiple(app: str, product: str, of: str, times: float, apply: bool) -> None:
    """A one-time purchase priced in every storefront at `times` the subscription `of` there:
    the storefront's price point nearest to that. Every storefront gets a manual price, so none
    follows the base territory any more. Takes effect at once. Without `apply` only shows it."""
    item = in_app_purchase(app, product)
    subscription = next((s for s in subscriptions(app) if s["attributes"].get("productId") == of), None)
    if not subscription:
        sys.exit(f"No subscription {of}.")
    base, manual = iap_schedule(item["id"])
    if any(row["start"] and row["start"] > date.today().isoformat() for row in manual):
        sys.exit("A price change is already scheduled: set these prices in App Store Connect.")
    annual = current_subscription_prices(subscription["id"])
    rows, entries = [], []
    for territory in sorted(annual):
        points, _ = get_all(f"/v2/inAppPurchases/{item['id']}/pricePoints",
                            {"filter[territory]": territory, "limit": 200}, pages=20)
        priced = [p for p in points if p["attributes"].get("customerPrice") is not None]
        if not priced:
            rows.append([territory, annual[territory], "", "no price points: skipped"])
            continue
        target = annual[territory] * times
        point = min(priced, key=lambda p: abs(float(p["attributes"]["customerPrice"]) - target))
        chosen = float(point["attributes"]["customerPrice"])
        rows.append([territory, annual[territory], point["attributes"]["customerPrice"], f"{chosen / annual[territory]:.2f}"])
        entries.append(point["id"])
    table(f"{product} at {times:g} x {of}" + ("" if apply else " (dry run: --apply sets it)"),
          ["Territory", of, product, "Ratio"], rows)
    if base not in annual:
        sys.exit(f"The base territory {base} has no {of} price.")
    if not apply:
        return
    included = [{
        "type": "inAppPurchasePrices", "id": f"${{price{index}}}",
        "attributes": {"startDate": None},
        "relationships": {
            "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": item["id"]}},
            "inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": point_id}},
        },
    } for index, point_id in enumerate(entries)]
    send("POST", "/v1/inAppPurchasePriceSchedules", {
        "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
            "inAppPurchase": {"data": {"type": "inAppPurchases", "id": item["id"]}},
            "baseTerritory": {"data": {"type": "territories", "id": base}},
            "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": entry["id"]} for entry in included]},
        }},
        "included": included,
    })
    print(f"{product}: {len(entries)} storefronts set to {times:g} x {of}, from now.")


# The high-price tier ------------------------------------------------------------------------------

# Storefronts priced from the US price instead of Kazakhstan's (docs/promotion-plan.md §2): the
# US, Canada, the UK, the euro area, Switzerland, Scandinavia, Australia, Japan, Korea,
# Singapore and the UAE.
HIGH_TIER = ["USA", "CAN", "GBR", "AUT", "BEL", "BGR", "CYP", "DEU", "ESP", "EST", "FIN", "FRA", "GRC", "HRV",
             "IRL", "ITA", "LTU", "LUX", "LVA", "MLT", "NLD", "PRT", "SVK", "SVN", "CHE", "DNK", "NOR", "SWE",
             "AUS", "JPN", "KOR", "SGP", "ARE"]


def equalized(points_path: str, kind: str, price: str, territories: list[str]) -> dict[str, dict]:
    """Apple's equivalents of a US price in other storefronts: {territory: {id, price, currency}}.
    `points_path` lists the product's price points, `kind` is their resource type."""
    points, _ = get_all(points_path, {"filter[territory]": "USA", "limit": 200}, pages=20)
    usa = next((p for p in points if float(p["attributes"].get("customerPrice") or -1) == float(price)), None)
    if not usa:
        near = sorted(points, key=lambda p: abs(float(p["attributes"].get("customerPrice") or 0) - float(price)))[:4]
        sys.exit(f"{price} is not a US price point; the nearest: "
                 + ", ".join(p["attributes"].get("customerPrice") for p in near))
    found = {"USA": {"id": usa["id"], "price": usa["attributes"]["customerPrice"], "currency": "USD"}}
    others, included = get_all(f"/v1/{kind}/{usa['id']}/equalizations", {"include": "territory", "limit": 200}, pages=5)
    currencies = {item["id"]: item["attributes"].get("currency", "") for item in included if item["type"] == "territories"}
    for point in others:
        territory = (((point.get("relationships") or {}).get("territory") or {}).get("data") or {}).get("id")
        if territory:
            found[territory] = {"id": point["id"], "price": point["attributes"].get("customerPrice"),
                                "currency": currencies.get(territory, "")}
    return {territory: found[territory] for territory in territories if territory in found}


def push_tier(app: str, monthly: str, annual: str, lifetime: str, territories: list[str], apply: bool) -> None:
    """Tenra Pro in the high-price storefronts at Apple's local equivalents of three US prices.
    Subscriptions change in two days and current subscribers keep what they pay; the one-time
    purchase changes at once, and its other manual prices are sent again as they stand.
    Without `apply` only shows the table."""
    found = {s["attributes"].get("productId"): s for s in subscriptions(app)}
    plans = [("tenra.pro.monthly", monthly), ("tenra.pro.annual", annual)]
    for product, _ in plans:
        if product not in found:
            sys.exit(f"No subscription {product}.")
    item = in_app_purchase(app, "tenra.pro.lifetime")
    base, manual = iap_schedule(item["id"])
    today = date.today().isoformat()
    if any((row["start"] and row["start"] > today) or row["end"] for row in manual):
        sys.exit("The one-time purchase has a scheduled price change: set its prices in App Store Connect.")

    new = {product: equalized(f"/v1/subscriptions/{found[product]['id']}/pricePoints", "subscriptionPricePoints",
                              price, territories) for product, price in plans}
    new_lifetime = equalized(f"/v2/inAppPurchases/{item['id']}/pricePoints", "inAppPurchasePricePoints",
                             lifetime, territories)
    now = {product: current_subscription_prices(found[product]["id"]) for product, _ in plans}
    by_hand = {row["territory"]: row["price"] for row in manual}

    rows = []
    for territory in territories:
        cells = [territory, (new["tenra.pro.annual"].get(territory) or {}).get("currency", "")]
        for product, _ in plans:
            target = new[product].get(territory)
            cells.append(f"{now[product].get(territory, '?'):g} → {target['price'] if target else 'no equivalent'}")
        target = new_lifetime.get(territory)
        was = by_hand.get(territory) or iap_automatic_price(item["id"], territory)
        cells.append(f"{was} → {target['price'] if target else 'no equivalent'}")
        rows.append(cells)
    table("Tenra Pro in the high-price storefronts" + ("" if apply else " (dry run: --apply sets it)"),
          ["Territory", "Currency", "Monthly", "Annual", "Lifetime"], rows)
    if not apply:
        return

    # Two days out: late in the UTC day App Store Connect already refuses tomorrow
    # ("must be on or after" the day after).
    start = (date.today() + timedelta(days=2)).isoformat()
    for product, _ in plans:
        for territory, point in new[product].items():
            if now[product].get(territory) == float(point["price"]):
                continue
            send("POST", "/v1/subscriptionPrices", {"data": {
                "type": "subscriptionPrices",
                "attributes": {"preserveCurrentPrice": True, "startDate": start},
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": found[product]["id"]}},
                    "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": point["id"]}},
                    "territory": {"data": {"type": "territories", "id": territory}},
                },
            }})
        print(f"{product}: {len(new[product])} storefronts from {start}; current subscribers keep their price.")

    kept = [row["point"] for row in manual if row["territory"] not in new_lifetime]
    entries = kept + [point["id"] for point in new_lifetime.values()]
    included = [{
        "type": "inAppPurchasePrices", "id": f"${{price{index}}}",
        "attributes": {"startDate": None},
        "relationships": {
            "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": item["id"]}},
            "inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": point_id}},
        },
    } for index, point_id in enumerate(entries)]
    send("POST", "/v1/inAppPurchasePriceSchedules", {
        "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
            "inAppPurchase": {"data": {"type": "inAppPurchases", "id": item["id"]}},
            "baseTerritory": {"data": {"type": "territories", "id": base}},
            "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": entry["id"]} for entry in included]},
        }},
        "included": included,
    })
    print(f"tenra.pro.lifetime: {len(new_lifetime)} storefronts from now.")


# Featuring nominations ----------------------------------------------------------------------------


def open_nominations() -> list[dict]:
    """Drafts and nominations already sent; the list takes one state at a time."""
    found = []
    for state in ("DRAFT", "SUBMITTED"):
        items, _ = get_all("/v1/nominations", {"filter[state]": state, "limit": 50})
        found += items
    return found

NOMINATION = Path(__file__).resolve().parent / "nomination.json"


def nominations(app: str) -> None:
    """The featuring nominations in App Store Connect. Read only."""
    items = open_nominations()
    table("Featuring nominations", ["Name", "Type", "State", "From", "Until"],
          [[n["attributes"].get("name"), n["attributes"].get("type"), n["attributes"].get("state"),
            (n["attributes"].get("publishStartDate") or "")[:10], (n["attributes"].get("publishEndDate") or "")[:10]]
           for n in items])


def push_nomination(app: str, submit: bool) -> None:
    """A featuring nomination from appstore/nomination.json: a draft in App Store Connect (Featuring
    → Nominations), or sent to Apple with `submit`. A nomination of the same name is updated,
    not doubled; one already sent changes only with `submit`, and stays sent: Apple takes every
    field of it but the type and the related apps."""
    wanted = json.loads(NOMINATION.read_text(encoding="utf-8"))
    attributes = {key: wanted[key] for key in ("name", "type", "description", "notes", "deviceFamilies", "locales")
                  if wanted.get(key)}
    if len(wanted["description"]) > 1000:
        sys.exit(f"The description is {len(wanted['description'])} characters; App Store Connect takes 1000.")
    if len(wanted.get("notes", "")) > 500:
        sys.exit(f"The notes are {len(wanted['notes'])} characters; App Store Connect takes 500.")
    attributes["publishStartDate"] = wanted["publishStartDate"] + "T00:00:00Z"
    if wanted.get("publishEndDate"):
        attributes["publishEndDate"] = wanted["publishEndDate"] + "T00:00:00Z"
    attributes["submitted"] = submit
    existing = open_nominations()
    same = next((n for n in existing if n["attributes"].get("name") == wanted["name"]), None)
    if same and same["attributes"].get("state") == "SUBMITTED":
        if not submit:
            print(f"Already sent to Apple: {wanted['name']}. --submit updates it there.")
            return
        del attributes["type"]
        send("PATCH", f"/v1/nominations/{same['id']}", {"data": {
            "type": "nominations", "id": same["id"], "attributes": attributes}})
        kept = get(f"/v1/nominations/{same['id']}")["data"]["attributes"]
        different = [key for key in ("name", "description", "notes") if kept.get(key) != attributes.get(key)]
        different += [key for key in ("publishStartDate", "publishEndDate")
                      if (kept.get(key) or "")[:10] != (wanted.get(key) or "")]
        if kept.get("state") != "SUBMITTED" or different:
            sys.exit(f"Updated, but App Store Connect answers {kept.get('state')}, "
                     f"different from the file: {', '.join(different) or 'nothing'}.")
        print(f"Updated at Apple: {wanted['name']} (SUBMITTED, {wanted['publishStartDate']} "
              f"to {wanted.get('publishEndDate')}); the texts are the file's.")
        return
    related = {"relatedApps": {"data": [{"type": "apps", "id": app}]}}
    if same:
        send("PATCH", f"/v1/nominations/{same['id']}", {"data": {
            "type": "nominations", "id": same["id"], "attributes": attributes, "relationships": related}})
    else:
        send("POST", "/v1/nominations", {"data": {
            "type": "nominations", "attributes": attributes, "relationships": related}})
    print(f"{'Sent to Apple' if submit else 'Draft saved'}: {wanted['name']} "
          f"({wanted['type']}, from {wanted['publishStartDate']}).")


# Retention message --------------------------------------------------------------------------------

RETENTION = Path(__file__).resolve().parent / "retention-message.json"
RETENTION_HEADER_MAX = 66
RETENTION_BODY_MAX = 144
RETENTION_EDITABLE = {"PREPARE_FOR_SUBMISSION", "REJECTED", "DEVELOPER_REJECTED"}
RETENTION_IMAGE_SIZES = {(3840, 2160), (5244, 2950)}


def retention_config(path: Path = RETENTION) -> dict:
    """appstore/retention-message.json, checked: Apple's lengths (header 66, body 144), no em
    dash (user rule), and no price or offer in the text (App Review rejects those)."""
    config = json.loads(path.read_text(encoding="utf-8"))
    problems = []
    for locale, text in config["localizations"].items():
        header, body = text.get("header", ""), text.get("body", "")
        if not header or not body:
            problems.append(f"{locale}: header and body are both required")
        if len(header) > RETENTION_HEADER_MAX:
            problems.append(f"{locale}: header is {len(header)} characters, Apple takes {RETENTION_HEADER_MAX}")
        if len(body) > RETENTION_BODY_MAX:
            problems.append(f"{locale}: body is {len(body)} characters, Apple takes {RETENTION_BODY_MAX}")
        if "—" in header + body:
            problems.append(f"{locale}: an em dash")
        if re.search(r"[$€£₸₽¥₩%]", header + body):
            problems.append(f"{locale}: a price or a discount sign (App Review rejects them)")
    image = config.get("image")
    if image:
        size = png_size(ROOT / image) if (ROOT / image).exists() else None
        if size not in RETENTION_IMAGE_SIZES:
            problems.append(f"image {image}: {size or 'missing'}, Apple takes "
                            + " or ".join(f"{w}x{h}" for w, h in RETENTION_IMAGE_SIZES))
    if problems:
        sys.exit("appstore/retention-message.json:\n  " + "\n  ".join(problems))
    return config


def png_size(path: Path) -> tuple[int, int] | None:
    """Width and height from a PNG's header (no image library in Actions)."""
    head = path.read_bytes()[:24]
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")


def retention_messages(app: str) -> None:
    """The app's retention messages: their versions with review state and locales, and the
    subscriptions each one is on. Read only."""
    messages, _ = get_all(f"/v1/apps/{app}/retentionMessages", {"limit": 10})
    rows = []
    for message in messages:
        on, _ = get_all(f"/v1/retentionMessages/{message['id']}/subscriptions", {"limit": 50})
        products = ", ".join(s["attributes"].get("productId", "?") for s in on) or "none"
        versions, _ = get_all(f"/v1/retentionMessages/{message['id']}/versions", {"limit": 10})
        for version in versions or [{"id": "-", "attributes": {}}]:
            locales = []
            if version["id"] != "-":
                items, _ = get_all(f"/v1/retentionMessageVersions/{version['id']}/localizations", {"limit": 50})
                locales = sorted(item["attributes"].get("locale", "?") for item in items)
            rows.append([message["attributes"].get("referenceName"), version["id"],
                         version["attributes"].get("state", "-"), len(locales), products])
    table("Retention messages", ["Reference name", "Version", "State", "Locales", "Subscriptions"], rows)


def retention_image(app: str, version_id: str, path: Path) -> str:
    """The image above the message: one for every language (it belongs to the version), from the
    asset library (uploaded once, by content), placed as RETENTION_MESSAGE_ASSET. A placement can't
    be edited: one showing another image is deleted first."""
    library = get(f"/v1/apps/{app}/assetLibrary")["data"]["id"]
    images, _ = get_all(f"/v1/appAssetLibraries/{library}/images", {"limit": 200})
    image_id = library_image(library, {i["attributes"].get("referenceName"): i for i in images}, path)
    current = get(f"/v1/retentionMessageVersions/{version_id}/placement", {"include": "image"}).get("data")
    if current:
        shown = ((current.get("relationships") or {}).get("image") or {}).get("data") or {}
        if shown.get("id") == image_id:
            return "unchanged"
        request(f"/v1/appAssetLibraryPlacements/{current['id']}", method="DELETE")
    send("POST", "/v1/appAssetLibraryPlacements", {"data": {
        "type": "appAssetLibraryPlacements",
        "attributes": {"placementType": "RETENTION_MESSAGE_ASSET"},
        "relationships": {
            "retentionMessageVersion": {"data": {"type": "retentionMessageVersions", "id": version_id}},
            "image": {"data": {"type": "appAssetLibraryImages", "id": image_id}},
        },
    }})
    return f"placed ({path.name})"


def push_retention_message(app: str, apply: bool) -> None:
    """The retention message of appstore/retention-message.json (what Apple shows when someone
    starts to cancel the subscription): the message, a version in preparation with header and
    body in every locale of the file, and the file's subscriptions assigned to it. Not submitted:
    `prepare-review` adds a version in preparation to the release's submission. Without `apply`
    it only shows what it would write. A message of the same reference name is reused, its
    version in preparation updated (a new version when the last one is in review or live)."""
    config = retention_config()
    name = config["referenceName"]
    wanted = config["localizations"]
    table(f"Retention message {name!r}", ["Locale", "Header", "Body (characters)"],
          [[locale, text["header"], len(text["body"])] for locale, text in wanted.items()])
    by_product = {item["attributes"].get("productId"): item for item in subscriptions(app)}
    missing = [product for product in config["subscriptions"] if product not in by_product]
    if missing:
        sys.exit(f"No subscription with product id {', '.join(missing)} in App Store Connect.")
    messages, _ = get_all(f"/v1/apps/{app}/retentionMessages", {"limit": 10})
    message = next((m for m in messages if m["attributes"].get("referenceName") == name), None)
    if not apply:
        image = f", the image {config['image']}" if config.get("image") else ""
        print(f"Dry run: {'updates' if message else 'creates'} {name!r} with {len(wanted)} locale(s){image} and assigns it "
              f"to {', '.join(config['subscriptions'])}. Add --apply to write it.")
        return

    if not message:
        message = send("POST", "/v1/retentionMessages", {"data": {
            "type": "retentionMessages", "attributes": {"referenceName": name},
            "relationships": {"app": {"data": {"type": "apps", "id": app}}},
        }})["data"]
        print(f"Created the message {name!r} ({message['id']}).", flush=True)
    versions, _ = get_all(f"/v1/retentionMessages/{message['id']}/versions", {"limit": 10})
    version = next((v for v in versions if v["attributes"].get("state") in RETENTION_EDITABLE), None)
    if not version:
        version = send("POST", "/v1/retentionMessageVersions", {"data": {
            "type": "retentionMessageVersions",
            "relationships": {"retentionMessage": {"data": {"type": "retentionMessages", "id": message["id"]}}},
        }})["data"]
        print(f"Created version {version['id']} (text only).", flush=True)

    existing, _ = get_all(f"/v1/retentionMessageVersions/{version['id']}/localizations", {"limit": 50})
    by_locale = {item["attributes"].get("locale"): item for item in existing}
    written = 0
    for locale, text in wanted.items():
        attributes = {"header": text["header"], "body": text["body"]}
        current = by_locale.get(locale)
        if current:
            if all(current["attributes"].get(key) == value for key, value in attributes.items()):
                continue
            send("PATCH", f"/v1/retentionMessageLocalizations/{current['id']}", {"data": {
                "type": "retentionMessageLocalizations", "id": current["id"], "attributes": attributes}})
        else:
            send("POST", "/v1/retentionMessageLocalizations", {"data": {
                "type": "retentionMessageLocalizations", "attributes": {"locale": locale, **attributes},
                "relationships": {"retentionMessageVersion": {
                    "data": {"type": "retentionMessageVersions", "id": version["id"]}}},
            }})
        written += 1
    extra = sorted(set(by_locale) - set(wanted))

    for product in config["subscriptions"]:
        subscription_id = by_product[product]["id"]
        linked = (get(f"/v1/subscriptions/{subscription_id}/relationships/retentionMessage").get("data") or {}).get("id")
        if linked == message["id"]:
            continue
        # Each subscription has one message: assigning replaces whatever was there.
        send("PATCH", f"/v1/subscriptions/{subscription_id}/relationships/retentionMessage",
             {"data": {"type": "retentionMessages", "id": message["id"]}})
        print(f"  {product}: assigned{' (replaced another message)' if linked else ''}", flush=True)

    if config.get("image"):
        print(f"  image: {retention_image(app, version['id'], ROOT / config['image'])}", flush=True)

    state = get(f"/v1/retentionMessageVersions/{version['id']}").get("data", {}).get("attributes", {}).get("state")
    print(f"Retention message {name!r}: version {version['id']} ({state}), {written} locale(s) written, "
          f"{len(wanted)} in the file" + (f", also in App Store Connect: {', '.join(extra)}" if extra else "")
          + ". Not submitted: prepare-review adds it to the release's submission.")


# In-app events -----------------------------------------------------------------------------------

EVENTS = Path(__file__).resolve().parent / "app-events.json"
EVENT_NAME_MAX, EVENT_SHORT_MAX, EVENT_LONG_MAX, EVENT_REFERENCE_MAX = 30, 50, 120, 64
EVENT_LONGEST = timedelta(days=31)     # an event runs 31 days at most
EVENT_PROMOTED = timedelta(days=14)    # and is shown up to 14 days before it starts
# Where metadata can still change; an event in review, approved or published is left alone.
EVENT_EDITABLE = {"DRAFT", "READY_FOR_REVIEW", "REJECTED", "DEVELOPER_REJECTED"}
# The art: placement type, aspect ratio (width / height), smallest and largest size.
EVENT_ART = {
    "card": ("EVENT_CARD_ASSET", 16 / 9, (1920, 1080), (3840, 2160)),
    "details": ("EVENT_DETAILS_PAGE_ASSET", 9 / 16, (1080, 1920), (2160, 3840)),
}


def event_time(stamp: str) -> datetime:
    return datetime.fromisoformat(stamp.replace("Z", "+00:00"))


def png_has_alpha(path: Path) -> bool:
    """A PNG's colour type (IHDR byte 25): 4 and 6 carry an alpha channel, which Apple refuses."""
    return path.read_bytes()[25] in (4, 6)


def app_events_config(path: Path = EVENTS) -> list[dict]:
    """appstore/app-events.json, checked before anything is written: Apple's lengths (name 30,
    short description 50, long description 120, reference name 64), no em dash (user rule), the
    schedule (31 days at most, shown at most 14 days before the start) and the art (16:9 card,
    9:16 details page, sizes, PNG without alpha)."""
    events = json.loads(path.read_text(encoding="utf-8"))["events"]
    problems = []
    for event in events:
        name = event["referenceName"]
        if len(name) > EVENT_REFERENCE_MAX:
            problems.append(f"{name}: reference name over {EVENT_REFERENCE_MAX} characters")
        if event.get("primaryLocale") not in event["localizations"]:
            problems.append(f"{name}: primaryLocale {event.get('primaryLocale')!r} has no texts")
        # App Store Connect refuses an event without its deep link at review (HTTP 409): the
        # app's own scheme, which AppCoordinator.handleDeepLink routes.
        if not str(event.get("deepLink", "")).startswith("tenra://"):
            problems.append(f"{name}: deepLink must be a tenra:// link (App Store Connect requires one)")
        for locale, text in event["localizations"].items():
            for field, limit in (("name", EVENT_NAME_MAX), ("shortDescription", EVENT_SHORT_MAX),
                                 ("longDescription", EVENT_LONG_MAX)):
                value = text.get(field, "")
                if not value:
                    problems.append(f"{name} {locale}: {field} is empty")
                elif len(value) > limit:
                    problems.append(f"{name} {locale}: {field} is {len(value)} characters, Apple takes {limit}")
                if "\u2014" in value:
                    problems.append(f"{name} {locale}: {field} has an em dash")
        schedule = event["schedule"]
        publish, start, end = (event_time(schedule[key]) for key in ("publishStart", "eventStart", "eventEnd"))
        if not publish <= start < end:
            problems.append(f"{name}: the dates must run publishStart <= eventStart < eventEnd")
        if end - start > EVENT_LONGEST:
            problems.append(f"{name}: runs {(end - start).days} days, Apple allows {EVENT_LONGEST.days}")
        if start - publish > EVENT_PROMOTED:
            problems.append(f"{name}: shown {(start - publish).days} days early, Apple allows {EVENT_PROMOTED.days}")
        for kind, file in (event.get("art") or {}).items():
            if kind not in EVENT_ART:
                problems.append(f"{name}: unknown art {kind!r} (card or details)")
                continue
            _, ratio, smallest, largest = EVENT_ART[kind]
            full = ROOT / file
            size = png_size(full) if full.exists() else None
            if not size:
                problems.append(f"{name}: {file} is missing or not a PNG")
                continue
            w, h = size
            if abs(w / h - ratio) > 0.01 or not (smallest[0] <= w <= largest[0] and smallest[1] <= h <= largest[1]):
                problems.append(f"{name}: {file} is {w}x{h}, the {kind} takes {smallest[0]}x{smallest[1]} "
                                f"to {largest[0]}x{largest[1]}")
            if png_has_alpha(full):
                problems.append(f"{name}: {file} has an alpha channel, Apple refuses it")
    if problems:
        sys.exit("appstore/app-events.json:\n  " + "\n  ".join(problems))
    return events


def available_territories(app: str) -> list[str]:
    """The storefronts the app is sold in (the EU stays out until the DSA status is verified)."""
    holder = get(f"/v1/apps/{app}/appAvailabilityV2")["data"]
    items, _ = get_all(f"/v2/appAvailabilities/{holder['id']}/territoryAvailabilities",
                       {"limit": 200, "include": "territory"})
    found = []
    for item in items:
        if item["attributes"].get("available"):
            found.append(((item.get("relationships", {}).get("territory", {}) or {}).get("data") or {}).get("id"))
    return sorted(t for t in found if t)


def app_events(app: str) -> None:
    """The app's in-app events: state, dates of the first schedule and locales. Read only."""
    events, _ = get_all(f"/v1/apps/{app}/appEvents", {"limit": 50})
    rows = []
    for event in events:
        attributes = event["attributes"]
        schedule = (attributes.get("territorySchedules") or [{}])[0]
        locales, _ = get_all(f"/v1/appEvents/{event['id']}/localizations", {"limit": 50})
        rows.append([attributes.get("referenceName"), attributes.get("eventState"), attributes.get("badge"),
                     (schedule.get("publishStart") or "")[:16], (schedule.get("eventStart") or "")[:16],
                     (schedule.get("eventEnd") or "")[:16], len(schedule.get("territories") or []), len(locales)])
    table("In-app events", ["Reference name", "State", "Badge", "Shown from", "Starts", "Ends", "Storefronts",
                            "Locales"], rows)


def push_app_event(app: str, only: str | None, apply: bool, submit: bool) -> None:
    """The in-app events of appstore/app-events.json: each event (by reference name), its schedule,
    texts in every locale of the file and its card and details art, placed from the asset library
    on every localization. Without `apply` it only shows what it would write. An event in review,
    approved or published is left alone. `submit` sends the written events for review in one
    submission (only when the founder said so)."""
    events = [e for e in app_events_config() if not only or only.lower() in e["referenceName"].lower()]
    if not events:
        sys.exit(f"No event in appstore/app-events.json matches {only!r}.")
    existing, _ = get_all(f"/v1/apps/{app}/appEvents", {"limit": 50})
    by_name = {e["attributes"].get("referenceName"): e for e in existing}
    library, images = None, None
    written_events, used_images = [], set()
    for event in events:
        name = event["referenceName"]
        schedule = dict(event["schedule"])
        table(f"In-app event {name!r} ({event['badge']}, {schedule['eventStart'][:10]} to {schedule['eventEnd'][:10]}, "
              f"shown from {schedule['publishStart'][:10]})",
              ["Locale", "Name", "Short description", "Long (characters)"],
              [[locale, text["name"], text["shortDescription"], len(text["longDescription"])]
               for locale, text in event["localizations"].items()])
        current = by_name.get(name)
        state = current["attributes"].get("eventState") if current else None
        if current and state not in EVENT_EDITABLE:
            print(f"{name!r} is {state}: left alone.")
            continue
        if not apply:
            print(f"Dry run: {'updates' if current else 'creates'} {name!r} with {len(event['localizations'])} "
                  f"locale(s) and art {', '.join(event.get('art') or {}) or 'none'}. Add --apply to write it.")
            continue
        territories = schedule.pop("territories", "available")
        if territories == "available":
            territories = available_territories(app)
        attributes = {key: event[key] for key in ("referenceName", "badge", "purpose", "priority", "primaryLocale",
                                                  "purchaseRequirement", "deepLink") if event.get(key)}
        attributes["territorySchedules"] = [{**schedule, "territories": territories}]
        if current:
            send("PATCH", f"/v1/appEvents/{current['id']}", {"data": {
                "type": "appEvents", "id": current["id"], "attributes": attributes}})
            event_id = current["id"]
        else:
            event_id = send("POST", "/v1/appEvents", {"data": {
                "type": "appEvents", "attributes": attributes,
                "relationships": {"app": {"data": {"type": "apps", "id": app}}},
            }})["data"]["id"]
            print(f"Created {name!r} ({event_id}).", flush=True)

        written, placed = 0, []
        locales, _ = get_all(f"/v1/appEvents/{event_id}/localizations", {"limit": 50})
        by_locale = {item["attributes"].get("locale"): item for item in locales}
        for locale, text in event["localizations"].items():
            fields = {key: text[key] for key in ("name", "shortDescription", "longDescription")}
            item = by_locale.get(locale)
            if item and all(item["attributes"].get(key) == value for key, value in fields.items()):
                localization_id = item["id"]
            elif item:
                send("PATCH", f"/v1/appEventLocalizations/{item['id']}", {"data": {
                    "type": "appEventLocalizations", "id": item["id"], "attributes": fields}})
                localization_id = item["id"]
                written += 1
            else:
                localization_id = send("POST", "/v1/appEventLocalizations", {"data": {
                    "type": "appEventLocalizations", "attributes": {"locale": locale, **fields},
                    "relationships": {"appEvent": {"data": {"type": "appEvents", "id": event_id}}},
                }})["data"]["id"]
                written += 1
            for kind, file in (event.get("art") or {}).items():
                if library is None:
                    library = get(f"/v1/apps/{app}/assetLibrary")["data"]["id"]
                    found, _ = get_all(f"/v1/appAssetLibraries/{library}/images", {"limit": 200})
                    images = {i["attributes"].get("referenceName"): i for i in found}
                image_id = library_image(library, images, ROOT / file)
                used_images.add(image_id)
                result = place("appEventLocalization", localization_id, EVENT_ART[kind][0], image_id)
                if result != "unchanged":
                    placed.append(f"{locale} {kind}")
        extra = sorted(set(by_locale) - set(event["localizations"]))
        state = get(f"/v1/appEvents/{event_id}")["data"]["attributes"].get("eventState")
        print(f"{name!r}: {state}, {written} locale(s) written, art placed on {len(placed)}"
              + (f", also in App Store Connect: {', '.join(extra)}" if extra else ""), flush=True)
        written_events.append(event_id)
    if submit and written_events:
        # The event takes its art to review itself: an image added as an item of its own ("a
        # standalone review") locks the asset, and App Store Connect then refuses the event. Such
        # items of the event's art come out of the open draft first. One submission for all the
        # events: App Store Connect keeps one submission in review at a time.
        drop_standalone_images(app, used_images)
        submit_for_review(app, [("appEvent", event_id) for event_id in written_events])


def drop_standalone_images(app: str, image_ids: set[str]) -> None:
    """Take these asset library images out of the open draft submission, if they are items of it."""
    open_ones, _ = get_all("/v1/reviewSubmissions",
                           {"filter[app]": app, "filter[platform]": "IOS", "filter[state]": "READY_FOR_REVIEW"})
    for submission in open_ones:
        items, _ = get_all(f"/v1/reviewSubmissions/{submission['id']}/items",
                           {"limit": 200, "include": "appAssetLibraryImage"})
        for item in items:
            image = (((item.get("relationships") or {}).get("appAssetLibraryImage") or {}).get("data") or {})
            if image.get("id") in image_ids:
                request(f"/v1/reviewSubmissionItems/{item['id']}", method="DELETE")
                print(f"  took the image {image['id']} out of the draft submission: it goes with its event", flush=True)


# Review notes and the draft submission ------------------------------------------------------------

def review_notes_text(path: Path = NOTES) -> str:
    """The App Review notes of the submission checklist: the fenced block after its heading."""
    text = path.read_text(encoding="utf-8")
    match = re.search(r"\*\*App Review notes\*\*.*?```\n(.*?)```", text, re.S)
    if not match:
        sys.exit(f"No App Review notes block in {path.name}.")
    return match.group(1).strip()


def review_notes(app: str, version: str, apply: bool) -> None:
    """The version's App Review notes from docs/release-notes.md (contact details are left as
    they are and never printed). Without `apply` only shows them."""
    record = store_version(app, version)
    notes = review_notes_text()
    print(notes)
    if not apply:
        print("\n(dry run: --apply sets these notes)")
        return
    try:
        detail = get(f"/v1/appStoreVersions/{record['id']}/appStoreReviewDetail")["data"]
    except ApiError as error:
        if error.code != 404:
            raise
        detail = None
    if detail:
        send("PATCH", f"/v1/appStoreReviewDetails/{detail['id']}", {"data": {
            "type": "appStoreReviewDetails", "id": detail["id"], "attributes": {"notes": notes}}})
        print(f"App Review notes set on {version}.")
        return
    # A version without review details yet: the contact details of the latest version that has them.
    found, _ = get_all(f"/v1/apps/{app}/appStoreVersions", {"filter[platform]": "IOS", "limit": 20})
    contact = {}
    for other in sorted(found, key=lambda v: v["attributes"].get("createdDate") or "", reverse=True):
        if other["id"] == record["id"]:
            continue
        try:
            attrs = get(f"/v1/appStoreVersions/{other['id']}/appStoreReviewDetail")["data"]["attributes"]
        except ApiError:
            continue
        contact = {k: attrs[k] for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail",
                                          "demoAccountRequired") if attrs.get(k) is not None}
        break
    send("POST", "/v1/appStoreReviewDetails", {"data": {
        "type": "appStoreReviewDetails", "attributes": {**contact, "notes": notes},
        "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": record["id"]}}}}})
    print(f"App Review notes set on {version} (contact details from the previous version).")


def prepare_review(app: str, version: str, submit: bool = False, expected_build: str | None = None) -> None:
    """A draft review submission with the version and every custom page version in preparation:
    App Store Connect checks each item as it is added (a missing build, screenshot or text is
    refused here). Not submitted, so the founder sends the whole release with one button, unless
    `submit` (--submit, when the founder asked for the release to go): then it goes to review.
    With `expected_build` (--build N) nothing is added unless the version carries that build."""
    record = store_version(app, version)
    build = (get(f"/v1/appStoreVersions/{record['id']}/build").get("data") or {}).get("attributes", {}).get("version")
    print(f"Version {version}: build {build or 'none'}", flush=True)
    if expected_build and build != expected_build:
        sys.exit(f"Version {version} carries build {build or 'none'}, not {expected_build}: "
                 f"run prepare-version --version {version} --build {expected_build} first.")
    items = [("appStoreVersion", record["id"])]
    pages, _ = get_all(f"/v1/apps/{app}/appCustomProductPages", {"limit": 50})
    for page in pages:
        versions, _ = get_all(f"/v1/appCustomProductPages/{page['id']}/appCustomProductPageVersions", {"limit": 10})
        for page_version in versions:
            if page_version["attributes"].get("state") in CPP_EDITABLE:
                items.append(("appCustomProductPageVersion", page_version["id"]))
                print(f"  {page['attributes'].get('name')}: version {page_version['id']}", flush=True)
    # A retention message in preparation (push-retention-message) goes with the release: it may
    # promise what the release brings.
    messages, _ = get_all(f"/v1/apps/{app}/retentionMessages", {"limit": 10})
    for message in messages:
        versions, _ = get_all(f"/v1/retentionMessages/{message['id']}/versions", {"limit": 10})
        for message_version in versions:
            if message_version["attributes"].get("state") in RETENTION_EDITABLE:
                items.append(("retentionMessageVersion", message_version["id"]))
                print(f"  retention message {message['attributes'].get('referenceName')}: version "
                      f"{message_version['id']}", flush=True)
    submit_for_review(app, items, lenient={"appCustomProductPageVersion", "retentionMessageVersion"}, submit=submit)


# Version screenshots -----------------------------------------------------------------------------

CAPTIONS = ROOT / "scripts" / "screenshot_captions.json"


def push_version_screenshots(app: str, version: str, locales: list[str] | None) -> None:
    """The version's own 6.9" screenshots: per locale, the frames of `defaultOrder` (or the
    locale's own order) from screenshots/final/<locale>/, or from the folder `screenshot_source`
    names (en-GB: kk/). Only a version in preparation. Goes through the version's
    localizations, so kk, which App Store Connect does not have, is reached only through en-GB."""
    captions = json.loads(CAPTIONS.read_text(encoding="utf-8"))
    config = page_config()
    found, _ = get_all(f"/v1/apps/{app}/appStoreVersions",
                       {"filter[versionString]": version, "filter[platform]": "IOS"})
    if not found:
        sys.exit(f"Version {version} does not exist: run prepare-version first.")
    record = found[0]
    state = record["attributes"].get("appVersionState") or record["attributes"].get("appStoreState")
    if state not in EDITABLE:
        sys.exit(f"Version {version} is {state}: its screenshots can't be changed now.")
    existing, _ = get_all(f"/v1/appStoreVersions/{record['id']}/appStoreVersionLocalizations", {"limit": 50})
    rows = []
    for item in existing:
        locale = item["attributes"]["locale"]
        if locales and locale not in locales:
            continue
        source = screenshot_source(locale)
        settings = captions["locales"].get(source, {})
        frames = settings.get("order") or captions["defaultOrder"]
        files = frame_files(config, frames, source)
        print(f"{locale}: {len(files)} frames", flush=True)
        set_id = screenshot_set("appStoreVersionLocalization", item["id"])
        result = put_screenshots(set_id, files)
        print(f"{locale}: {result}", flush=True)
        rows.append([locale, len(files), result])
    table(f"Screenshots, {version}", ["Locale", "Frames", "Result"], rows)


def store_version(app: str, version: str | None) -> dict:
    """The version named, or the latest one on the App Store."""
    params = {"filter[platform]": "IOS", "limit": 20}
    if version:
        params["filter[versionString]"] = version
    found, _ = get_all(f"/v1/apps/{app}/appStoreVersions", params)
    if not version:
        found = [v for v in found if v["attributes"].get("appStoreState") == "READY_FOR_DISTRIBUTION"
                 or v["attributes"].get("appVersionState") == "READY_FOR_DISTRIBUTION"]
        found.sort(key=lambda v: v["attributes"].get("createdDate") or "", reverse=True)
    if not found:
        sys.exit("No such version on the App Store.")
    return found[0]


def metadata(app: str, version: str | None, descriptions: bool = False) -> None:
    """The texts each localization shows, read only. Kazakhstan, Belarus, Uzbekistan and most
    storefronts index only English (U.K.) (Apple's "App Store localizations" table): without an
    en-GB localization they fall back to the primary language printed here. The keyword field is
    not public on the store, so in Actions (a public log) only its length shows."""
    primary = get(f"/v1/apps/{app}")["data"]["attributes"].get("primaryLocale")
    print(f"Primary language: {primary}\n")
    infos, _ = get_all(f"/v1/apps/{app}/appInfos", {"limit": 10})
    rows = []
    for info in infos:
        state = info["attributes"].get("appStoreState") or info["attributes"].get("state")
        localizations, _ = get_all(f"/v1/appInfos/{info['id']}/appInfoLocalizations", {"limit": 50})
        for item in sorted(localizations, key=lambda i: i["attributes"]["locale"]):
            a = item["attributes"]
            subtitle = a.get("subtitle") or ""
            rows.append([state, a["locale"], a.get("name") or "", subtitle, len(subtitle)])
    table("Name and subtitle (app info)", ["State", "Locale", "Name", "Subtitle", "Chars"], rows)

    record = store_version(app, version)
    in_actions = bool(os.environ.get("GITHUB_ACTIONS"))
    localizations, _ = get_all(f"/v1/appStoreVersions/{record['id']}/appStoreVersionLocalizations", {"limit": 50})
    rows = []
    for item in sorted(localizations, key=lambda i: i["attributes"]["locale"]):
        a = item["attributes"]
        words = a.get("keywords") or ""
        promo = (a.get("promotionalText") or "").replace("\n", " ")
        rows.append([a["locale"], promo, len(promo), len(a.get("description") or ""), len(words),
                     "(hidden in Actions)" if in_actions else words])
    table(f"Version {record['attributes'].get('versionString')}",
          ["Locale", "Promotional text", "Chars", "Description chars", "Keyword chars", "Keywords"], rows)
    if descriptions:
        for item in sorted(localizations, key=lambda i: i["attributes"]["locale"]):
            print(f"=== {item['attributes']['locale']}\n{item['attributes'].get('description') or ''}\n")


METADATA = Path(__file__).resolve().parent / "metadata.json"
OLD_SITE_HOST, SITE_HOST = "dkicekeeper.github.io", "dklapps.github.io"
TEXT_LIMITS = {"name": 30, "subtitle": 30, "promotionalText": 170, "keywords": 100, "description": 4000}


def metadata_config() -> dict:
    config = json.loads(METADATA.read_text(encoding="utf-8"))
    for locale, fields in config["locales"].items():
        for field, limit in TEXT_LIMITS.items():
            text = fields.get(field)
            if text is not None and len(text) > limit:
                sys.exit(f"{locale} {field} is {len(text)} characters; App Store Connect allows {limit}.")
            if text and "\u2014" in text:
                sys.exit(f"{locale} {field} has an em dash (user rule: none in store texts).")
    return config


def screenshot_source(locale: str) -> str:
    """The folder of screenshots/final (and screenshots/art) a locale takes: its own; when it has
    none, its `screenshotsFrom` in metadata.json, else its `copyFrom`. en-GB has the Russian texts
    (copyFrom ru) and the Kazakh frames and art (screenshotsFrom kk), decision D9."""
    if (ROOT / "screenshots" / "final" / locale).is_dir() or not METADATA.exists():
        return locale
    fields = metadata_config()["locales"].get(locale, {})
    return fields.get("screenshotsFrom") or fields.get("copyFrom", locale)


def screenshots_only() -> set[str]:
    """Folders of screenshots/final that are no App Store locale: a language App Store Connect
    lacks (kk), composed only for the locale that shows it through `screenshotsFrom` (en-GB).
    Nothing pushes them as a localization of their own."""
    if not METADATA.exists():
        return set()
    locales = metadata_config()["locales"]
    return {fields["screenshotsFrom"] for fields in locales.values() if fields.get("screenshotsFrom")} - set(locales)


def edited_keywords(current: str, fields: dict) -> tuple[str, list[str]]:
    """The keyword field after `keywords`, or after `keywordsRemove` and `keywordsAdd` applied to
    the field as it is; words that would pass 100 characters are left out and returned."""
    if "keywords" in fields:
        return fields["keywords"], []
    drop = {word.lower() for word in fields.get("keywordsRemove", [])}
    words = [w.strip() for w in current.split(",") if w.strip() and w.strip().lower() not in drop]
    no_room = []
    for word in fields.get("keywordsAdd", []):
        if word.lower() in {w.lower() for w in words}:
            continue
        if len(",".join(words + [word])) > TEXT_LIMITS["keywords"]:
            no_room.append(word)
        else:
            words.append(word)
    return ",".join(words), no_room


def app_info_changes(attrs: dict, fields: dict, policy: str | None, base: dict | None = None) -> dict:
    """What to write to a locale of the app info: name and subtitle from its `fields`, and the
    address of the privacy policy, the locale's own or the file's (`policy`). `base` is the
    `copyFrom` locale of a localization that does not exist yet: it gives the name, and the
    address only when the file has none."""
    wanted = {k: fields[k] for k in ("name", "subtitle") if k in fields}
    address = fields.get("privacyPolicyUrl", policy)
    if address:
        wanted["privacyPolicyUrl"] = address
    if base is not None:
        wanted = {"name": base.get("name"), "privacyPolicyUrl": base.get("privacyPolicyUrl"), **wanted}
    return {k: v for k, v in wanted.items() if v and attrs.get(k) != v}


def on_the_new_host(address: str | None) -> str | None:
    """The same page on the host the site lives on: the old one answers 404 and moves people on by
    a script, which Apple's checks do not run."""
    if not address:
        return address
    parts = urllib.parse.urlsplit(address)
    return parts._replace(netloc=SITE_HOST).geturl() if parts.netloc.lower() == OLD_SITE_HOST else address


def push_metadata(app: str, apply: bool) -> None:
    """The store texts of appstore/metadata.json. Name, subtitle and the privacy policy's address
    live in the app info and change only while a version is in preparation; promotional text changes
    any time; keywords, description, the support and marketing addresses belong to the version named
    in the file. A locale missing in App Store Connect is created from its `copyFrom` (description,
    URLs, What's New). Without `apply` nothing is written."""
    config = metadata_config()
    in_actions = bool(os.environ.get("GITHUB_ACTIONS"))
    shown = lambda field, text: f"({len(text)} characters)" if field == "keywords" and in_actions else text

    infos, _ = get_all(f"/v1/apps/{app}/appInfos", {"limit": 10})
    info = next((i for i in infos if (i["attributes"].get("state") or i["attributes"].get("appStoreState")) in EDITABLE), None)
    info_locs = {}
    if info:
        found, _ = get_all(f"/v1/appInfos/{info['id']}/appInfoLocalizations", {"limit": 50})
        info_locs = {item["attributes"]["locale"]: item for item in found}
    else:
        live = infos[0] if infos else None
        if live:
            found, _ = get_all(f"/v1/appInfos/{live['id']}/appInfoLocalizations", {"limit": 50})
            info_locs = {item["attributes"]["locale"]: item for item in found}

    found, _ = get_all(f"/v1/apps/{app}/appStoreVersions",
                       {"filter[versionString]": config["version"], "filter[platform]": "IOS"})
    if not found:
        sys.exit(f"Version {config['version']} does not exist: run prepare-version first.")
    record = found[0]
    editable = (record["attributes"].get("appVersionState") or record["attributes"].get("appStoreState")) in EDITABLE
    existing, _ = get_all(f"/v1/appStoreVersions/{record['id']}/appStoreVersionLocalizations", {"limit": 50})
    version_locs = {item["attributes"]["locale"]: item for item in existing}

    policy = config.get("privacyPolicyUrl")
    rows, addresses = [], []
    for locale, fields in config["locales"].items():
        source = fields.get("copyFrom")
        # App info: name, subtitle, the privacy policy's address.
        current = info_locs.get(locale)
        if not info:
            if policy or any(k in fields for k in ("name", "subtitle", "privacyPolicyUrl")):
                rows.append([locale, "name, subtitle, privacyPolicyUrl", "", "needs a version in preparation"])
        else:
            attrs = current["attributes"] if current else {}
            base = None if current else info_locs.get(source, {}).get("attributes", {})
            changes = app_info_changes(attrs, fields, policy, base)
            for field, value in changes.items():
                rows.append([locale, field, attrs.get(field) or "", value])
            if apply and changes:
                if current:
                    send("PATCH", f"/v1/appInfoLocalizations/{current['id']}", {"data": {
                        "type": "appInfoLocalizations", "id": current["id"], "attributes": changes}})
                else:
                    send("POST", "/v1/appInfoLocalizations", {"data": {
                        "type": "appInfoLocalizations", "attributes": {"locale": locale, **changes},
                        "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}}}})

        # Version: promotional text, keywords, description.
        current = version_locs.get(locale)
        if current is None and apply and editable:
            # A language added to the app info just now is added to the version in preparation
            # too, empty: update that one (a POST would get HTTP 409).
            found, _ = get_all(f"/v1/appStoreVersions/{record['id']}/appStoreVersionLocalizations", {"limit": 50})
            version_locs = {item["attributes"]["locale"]: item for item in found}
            current = version_locs.get(locale)
        if current is None and not editable:
            rows.append([locale, "version texts", "", f"no {locale} yet: created while a version is in preparation"])
            continue
        attrs = current["attributes"] if current else {}
        addresses.append([locale, attrs.get("supportUrl") or "", attrs.get("marketingUrl") or ""])
        changes = {}
        if "promotionalText" in fields:
            changes["promotionalText"] = fields["promotionalText"]
        if editable:
            if any(k in fields for k in ("keywords", "keywordsAdd", "keywordsRemove")):
                words, no_room = edited_keywords(attrs.get("keywords") or "", fields)
                changes["keywords"] = words
                if no_room:
                    rows.append([locale, "keywords", "", "no room for: " + ", ".join(no_room)])
            if "description" in fields:
                changes["description"] = fields["description"]
            if "descriptionReplace" in fields:
                text = attrs.get("description") or ""
                for now, new in fields["descriptionReplace"]:
                    if text.count(now) == 1:
                        text = text.replace(now, new)
                    elif new not in text:
                        rows.append([locale, "description", now, "not found once in the description: left as is"])
                if len(text) > TEXT_LIMITS["description"] or "\u2014" in text:
                    sys.exit(f"{locale} description: over {TEXT_LIMITS['description']} characters or an em dash.")
                changes["description"] = text
            if source:
                # A new localization, or the empty one App Store Connect made with the language,
                # takes what it lacks from `copyFrom`.
                base = version_locs.get(source, {}).get("attributes", {})
                for field in ("description", "supportUrl", "marketingUrl", "whatsNew"):
                    if base.get(field) and not attrs.get(field) and field not in changes:
                        changes[field] = base[field]
            for field in ("supportUrl", "marketingUrl"):
                address = changes.get(field) or attrs.get(field)
                if address:
                    changes[field] = on_the_new_host(address)
        elif any(k in fields for k in ("keywords", "keywordsAdd", "keywordsRemove", "description", "descriptionReplace")):
            rows.append([locale, "keywords, description", "", f"version {config['version']} is not in preparation"])
        changes = {k: v for k, v in changes.items() if attrs.get(k) != v}
        for field, value in changes.items():
            rows.append([locale, field, shown(field, attrs.get(field) or ""), shown(field, value)])
        if apply and changes:
            if current:
                send("PATCH", f"/v1/appStoreVersionLocalizations/{current['id']}", {"data": {
                    "type": "appStoreVersionLocalizations", "id": current["id"], "attributes": changes}})
            elif editable:
                send("POST", "/v1/appStoreVersionLocalizations", {"data": {
                    "type": "appStoreVersionLocalizations", "attributes": {"locale": locale, **changes},
                    "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": record["id"]}}}}})
    title = f"Store texts, {config['version']}" + ("" if apply else " (dry run: --apply writes them)")
    table(title, ["Locale", "Field", "Now", "New"], [[r[0], r[1], str(r[2]).replace("|", "/"), str(r[3]).replace("|", "/")] for r in rows])
    table(f"Support and marketing addresses of {config['version']}, as they were before this run",
          ["Locale", "Support", "Marketing"], addresses)


def store_pages(app: str, version: str | None) -> None:
    """What the store shows, read only: per localization of the version (the latest one on the
    App Store by default), each screenshot set and how many of its screenshots are files in
    screenshots/final/<locale>/ now (en-GB: kk/, `screenshot_source`); the header and search art
    and whether it is the file in screenshots/art/<locale>/; the product page tests
    with their state; the languages of each custom page's versions."""
    record = store_version(app, version)
    name = record["attributes"].get("versionString")
    localizations, _ = get_all(f"/v1/appStoreVersions/{record['id']}/appStoreVersionLocalizations", {"limit": 50})
    rows = []
    for item in sorted(localizations, key=lambda i: i["attributes"]["locale"]):
        locale = item["attributes"]["locale"]
        folder = ROOT / "screenshots" / "final" / screenshot_source(locale)
        ours = {hashlib.md5(path.read_bytes()).hexdigest() for path in folder.glob("*.png")} if folder.is_dir() else set()
        sets, _ = get_all(f"/v1/appStoreVersionLocalizations/{item['id']}/appScreenshotSets", {"limit": 50})
        if not sets:
            rows.append([locale, "none", 0, "-"])
        for screenshot_set_record in sets:
            shots, _ = get_all(f"/v1/appScreenshotSets/{screenshot_set_record['id']}/appScreenshots", {"limit": 50})
            current = sum(1 for shot in shots if shot["attributes"].get("sourceFileChecksum") in ours)
            rows.append([locale, screenshot_set_record["attributes"].get("screenshotDisplayType"), len(shots),
                         f"{current}/{len(shots)}" if ours else "no folder"])
    table(f"Screenshots of {name} (current = a file in screenshots/final/<locale>/, en-GB: kk/)",
          ["Locale", "Set", "Shots", "Current"], rows)

    rows = []
    for item in sorted(localizations, key=lambda i: i["attributes"]["locale"]):
        locale = item["attributes"]["locale"]
        shown = dict(placed_art("appStoreVersionLocalization", item["id"]))
        for placement_type, stem in CREATIVES.items():
            path = next((p for p in (ART / f / f"{stem}.png" for f in (locale, screenshot_source(locale))) if p.exists()), None)
            image = shown.get(placement_type)
            state = image["attributes"].get("state") if image else "-"
            current = bool(image and path and image["attributes"].get("referenceName") == art_reference(path))
            rows.append([locale, stem, state, "yes" if current else "no"])
    table(f"Header and search art of {name} (current = the file in screenshots/art/<locale>/)",
          ["Locale", "Art", "State", "Current"], rows)

    tests, _ = get_all(f"/v1/apps/{app}/appStoreVersionExperimentsV2", {"limit": 20})
    table("Product page tests", ["Name", "State", "Traffic", "Started", "Ends"],
          [[t["attributes"].get("name"), t["attributes"].get("state"), t["attributes"].get("trafficProportion"),
            (t["attributes"].get("startDate") or "")[:10], (t["attributes"].get("endDate") or "")[:10]] for t in tests])

    pages, _ = get_all(f"/v1/apps/{app}/appCustomProductPages", {"limit": 50})
    rows = []
    for page in pages:
        versions, _ = get_all(f"/v1/appCustomProductPages/{page['id']}/appCustomProductPageVersions", {"limit": 10})
        for page_version in versions:
            locs, _ = get_all(f"/v1/appCustomProductPageVersions/{page_version['id']}/appCustomProductPageLocalizations",
                              {"limit": 50})
            rows.append([page["attributes"].get("name"), page_version["attributes"].get("state"),
                         ", ".join(sorted(loc["attributes"]["locale"] for loc in locs))])
    table("Custom product pages", ["Page", "Version", "Languages"], rows)


# The iOS 27 creative assets (scripts/compose_store_art.py): placement type -> file stem.
CREATIVES = {"PRODUCT_PAGE_HEADER_ASSET": "header", "APP_STORE_SEARCH_RESULTS_ASSET": "search"}
ART = ROOT / "screenshots" / "art"


def page_slug(name: str) -> str:
    return name.lower().replace(" ", "-")


def library_image(library: str, existing: dict[str, dict], path: Path) -> str:
    """The asset library image holding `path`, uploaded unless an image with the same content is
    already there. The library has no checksum for creative assets, so the reference name carries
    one: tenra-<md5>-<file name>."""
    data = path.read_bytes()
    reference = art_reference(path)
    if reference in existing:
        return existing[reference]["id"]
    image = send("POST", "/v1/appAssetLibraryImages", {"data": {
        "type": "appAssetLibraryImages",
        "attributes": {"category": "CREATIVE_ASSETS", "fileName": path.name, "fileSize": len(data),
                       "referenceName": reference},
        "relationships": {"assetLibrary": {"data": {"type": "appAssetLibraries", "id": library}}},
    }})["data"]
    for operation in image["attributes"].get("uploadOperations") or []:
        # Presigned upload URLs: no App Store Connect token.
        chunk = data[operation["offset"]:operation["offset"] + operation["length"]]
        headers = {header["name"]: header["value"] for header in operation.get("requestHeaders") or []}
        upload = urllib.request.Request(operation["url"], data=chunk, method=operation["method"], headers=headers)
        try:
            with urllib.request.urlopen(upload, timeout=120):
                pass
        except urllib.error.HTTPError as error:
            raise ApiError(error.code, f"upload of {path.name} failed") from None
    # Committed with `uploaded` alone: this resource refuses a checksum.
    send("PATCH", f"/v1/appAssetLibraryImages/{image['id']}", {"data": {
        "type": "appAssetLibraryImages", "id": image["id"], "attributes": {"uploaded": True}}})
    for _ in range(60):
        attributes = get(f"/v1/appAssetLibraryImages/{image['id']}")["data"]["attributes"]
        state = attributes.get("state")
        if state == "FAILED":
            details = "; ".join(d.get("code", "") for d in attributes.get("stateDetails") or [])
            sys.exit(f"{path.relative_to(ROOT)}: App Store Connect refused it ({details or 'FAILED'}).")
        if state not in ("AWAITING_UPLOAD", "UPLOAD_COMPLETE"):
            break
        time.sleep(5)
    existing[reference] = image
    return image["id"]


def place(owner: str, owner_id: str, placement_type: str, image_id: str) -> str:
    """Put the image on a version or custom page localization (`owner`: appStoreVersionLocalization
    or appCustomProductPageLocalization). A placement can't be edited: one of the same type that
    shows another image is deleted first."""
    current, _ = get_all(f"/v1/{owner}s/{owner_id}/placements",
                         {"filter[placementType]": placement_type, "include": "image", "limit": 50})
    for placement in current:
        shown = ((placement.get("relationships") or {}).get("image") or {}).get("data") or {}
        if shown.get("id") == image_id:
            return "unchanged"
    for placement in current:
        request(f"/v1/appAssetLibraryPlacements/{placement['id']}", method="DELETE")
    send("POST", "/v1/appAssetLibraryPlacements", {"data": {
        "type": "appAssetLibraryPlacements",
        "attributes": {"placementType": placement_type},
        "relationships": {
            owner: {"data": {"type": owner + "s", "id": owner_id}},
            "image": {"data": {"type": "appAssetLibraryImages", "id": image_id}},
        },
    }})
    return "placed"


def placed_art(owner: str, owner_id: str) -> list[tuple[str, dict]]:
    """(placement type, image) of what a version or custom page localization shows. The library's
    list leaves out images App Review has not taken yet (2026-12-30): these are found only here."""
    placements, included = get_all(f"/v1/{owner}s/{owner_id}/placements", {"include": "image", "limit": 50})
    images = {item["id"]: item for item in included if item["type"] == "appAssetLibraryImages"}
    found = []
    for placement in placements:
        shown = ((placement.get("relationships") or {}).get("image") or {}).get("data") or {}
        if shown.get("id") in images:
            found.append((placement["attributes"].get("placementType"), images[shown["id"]]))
    return found


def art_reference(path: Path) -> str:
    """The library name of a file of screenshots/art: tenra-<md5>-<locale>-<file name>."""
    return f"tenra-{hashlib.md5(path.read_bytes()).hexdigest()[:16]}-{path.parent.name}-{path.name}"


def push_creatives(app: str, version: str | None, locales: list[str] | None, pages: bool, submit: bool) -> None:
    """The header and search art from screenshots/art/<locale>/ on every localization of the
    version (the latest one on the App Store by default: the art can change without a new
    version), and with `pages` on the custom pages' editable versions too (search-<page>.png,
    after push-custom-pages). With submit, sends the images App Review has not taken yet, and
    the page versions with `pages`, for review. A version already on the App Store takes only
    approved images: those show "after review", and running this again once App Review has
    approved them places them."""
    library = get(f"/v1/apps/{app}/assetLibrary")["data"]["id"]
    images, _ = get_all(f"/v1/appAssetLibraries/{library}/images", {"limit": 200})
    for image in images:
        # Our uploads App Store Connect refused: gone, so a fixed file uploads afresh.
        if (image["attributes"].get("referenceName") or "").startswith("tenra-") and image["attributes"].get("state") == "FAILED":
            request(f"/v1/appAssetLibraryImages/{image['id']}", method="DELETE")
    existing = {image["attributes"].get("referenceName"): image for image in images
                if image["attributes"].get("state") not in ("FAILED", "ARCHIVED")}
    used: set[str] = set()

    def art(locale: str, stem: str) -> Path | None:
        # A locale without its own art takes the art of the locale its screenshots come from
        # (en-GB: kk's, `screenshot_source`).
        for folder in dict.fromkeys([locale, screenshot_source(locale)]):
            path = ART / folder / f"{stem}.png"
            if path.exists():
                return path
        return None

    record = store_version(app, version)
    name = record["attributes"].get("versionString")
    localizations, _ = get_all(f"/v1/appStoreVersions/{record['id']}/appStoreVersionLocalizations", {"limit": 50})
    rows = []
    for item in sorted(localizations, key=lambda i: i["attributes"]["locale"]):
        locale = item["attributes"]["locale"]
        if locales and locale not in locales:
            continue
        for _, image in placed_art("appStoreVersionLocalization", item["id"]):
            existing.setdefault(image["attributes"].get("referenceName"), image)
        for placement_type, stem in CREATIVES.items():
            path = art(locale, stem)
            if not path:
                rows.append([name, locale, stem, "no file"])
                continue
            image_id = library_image(library, existing, path)
            used.add(image_id)
            try:
                result = place("appStoreVersionLocalization", item["id"], placement_type, image_id)
            except ApiError as error:
                # A version on the App Store takes only an image App Review has approved: the
                # image goes to review first, and a run after the approval places it.
                if error.code != 409 or "APPROVED" not in str(error):
                    raise
                result = "after review"
            rows.append([name, locale, stem, result])
            print(f"{name} {locale} {stem}: {result}", flush=True)

    ready = []
    if pages:
        config = page_config()
        found, _ = get_all(f"/v1/apps/{app}/appCustomProductPages", {"limit": 50})
        by_name = {page["attributes"]["name"]: page for page in found}
        for page in config["customPages"]:
            record = by_name.get(page["name"])
            if not record:
                rows.append([page["name"], "", "", "no page: run push-custom-pages first"])
                continue
            versions, _ = get_all(f"/v1/appCustomProductPages/{record['id']}/appCustomProductPageVersions", {"limit": 10})
            page_version = next((v for v in versions if v["attributes"].get("state") in CPP_IN_DRAFT), None) \
                or editable_cpp_version(record["id"])
            page_locs, _ = get_all(
                f"/v1/appCustomProductPageVersions/{page_version['id']}/appCustomProductPageLocalizations", {"limit": 50})
            for item in page_locs:
                locale = item["attributes"]["locale"]
                if locales and locale not in locales:
                    continue
                for _, image in placed_art("appCustomProductPageLocalization", item["id"]):
                    existing.setdefault(image["attributes"].get("referenceName"), image)
                for placement_type, stem in (("PRODUCT_PAGE_HEADER_ASSET", "header"),
                                             ("APP_STORE_SEARCH_RESULTS_ASSET", "search-" + page_slug(page["name"]))):
                    path = art(locale, stem)
                    if not path:
                        rows.append([page["name"], locale, stem, "no file"])
                        continue
                    image_id = library_image(library, existing, path)
                    used.add(image_id)
                    try:
                        result = place("appCustomProductPageLocalization", item["id"], placement_type, image_id)
                    except ApiError as error:
                        # A version in the draft keeps its art but takes no new placement.
                        if error.code != 409 or "not permitted" not in str(error):
                            raise
                        result = "not placed: the version is in the draft submission"
                    rows.append([page["name"], locale, stem, result])
                    print(f"{page['name']} {locale} {stem}: {result}", flush=True)
            ready.append(("appCustomProductPageVersion", page_version["id"]))
    table("Creative assets", ["Page", "Locale", "Art", "Result"], rows)

    if submit:
        # Every image placed here that App Review has not taken yet, from this run or an earlier one.
        waiting = [("appAssetLibraryImage", image_id) for image_id in sorted(used)
                   if get(f"/v1/appAssetLibraryImages/{image_id}")["data"]["attributes"].get("state")
                   in ("COMPLETE", "PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW", "REJECTED")]
        if not waiting and not ready:
            print("Nothing to submit.")
            return
        submit_for_review(app, waiting + ready, lenient={"appAssetLibraryImage"})


def reviews(app: str, limit: int) -> None:
    data = get(f"/v1/apps/{app}/customerReviews", {"sort": "-createdDate", "limit": limit})["data"]
    rows = []
    for review in data:
        a = review["attributes"]
        text = " ".join(f"{a.get('title') or ''}. {a.get('body') or ''}".split()).replace("|", "/")
        rows.append([(a.get("createdDate") or "")[:10], a.get("territory"), "★" * int(a.get("rating") or 0), text[:300]])
    table("Customer reviews (with text; star-only ratings are not in the API)", ["Date", "Store", "Rating", "Review"], rows)


def availability(app: str) -> None:
    holder = get(f"/v1/apps/{app}/appAvailabilityV2")["data"]
    items, included = get_all(f"/v2/appAvailabilities/{holder['id']}/territoryAvailabilities",
                              {"limit": 200, "include": "territory"})
    territory = {}
    for item in items:
        rel = (item.get("relationships", {}).get("territory", {}) or {}).get("data") or {}
        territory[item["id"]] = rel.get("id", "?")
    available = [territory[i["id"]] for i in items if i["attributes"].get("available")]
    statuses: dict[str, list[str]] = {}
    for item in items:
        for content_status in item["attributes"].get("contentStatuses") or []:
            statuses.setdefault(content_status, []).append(territory[item["id"]])
    print(f"Available in {len(available)} of {len(items)} storefronts.")
    eu_available = sorted(t for t in available if t in EU)
    print(f"EU: available in {len(eu_available)} of {len(EU)}" + (f" ({', '.join(eu_available)})" if eu_available else ""))
    table("Storefront statuses", ["Status", "Storefronts", "Examples"],
          [[s, len(t), ", ".join(sorted(t)[:12])] for s, t in sorted(statuses.items(), key=lambda kv: -len(kv[1]))])


# Lines of a crash report header that can point at a device or a person: never printed.
PRIVATE_HEADER = ("Incident Identifier", "CrashReporter Key", "Beta Identifier", "Anonymized UUID",
                  "Sleep/Wake UUID", "Report Version", "Coalition")


def crash_excerpt(text: str, limit: int = 90) -> str:
    """Exception type and reason, and the crashed thread's (or last exception's) backtrace."""
    lines = text.splitlines()
    keep = [line for line in lines[:60]
            if line.startswith(("Hardware Model", "OS Version", "Version:", "Exception Type", "Exception Codes",
                                "Exception Note", "Termination Reason", "Triggered by Thread", "Crashed Thread"))
            and not line.startswith(PRIVATE_HEADER)]
    start = next((i for i, line in enumerate(lines)
                  if line.startswith("Last Exception Backtrace") or (line.startswith("Thread") and " Crashed:" in line)), None)
    if start is not None:
        keep += [""] + lines[start:start + limit]
    if not keep:
        keep = [line for line in lines[:limit] if not line.strip().startswith(tuple(f'"{h}' for h in PRIVATE_HEADER))]
    return "\n".join(keep)


def crashes(app: str, number: str | None) -> None:
    result = get(f"/v1/apps/{app}/betaFeedbackCrashSubmissions", {
        "limit": "10", "sort": "-createdDate", "include": "build",
        "fields[betaFeedbackCrashSubmissions]": "createdDate,deviceModel,osVersion,build,crashLog",
        "fields[builds]": "version",
    })
    versions = {b["id"]: b["attributes"].get("version") for b in result.get("included", []) if b["type"] == "builds"}
    shown = 0
    for item in result.get("data", []):
        build_id = (item.get("relationships", {}).get("build", {}).get("data") or {}).get("id")
        version = versions.get(build_id, "?")
        if number and version != number:
            continue
        a = item.get("attributes", {})
        print(f"### Crash: build {version}, {a.get('createdDate', '')}, {a.get('deviceModel', '')}, iOS {a.get('osVersion', '')}")
        try:
            log = get(f"/v1/betaFeedbackCrashSubmissions/{item['id']}/crashLog")
            text = log.get("data", {}).get("attributes", {}).get("logText", "")
        except ApiError as error:
            text = f"(report unavailable: {error})"
        print(crash_excerpt(text) + "\n")
        shown += 1
    if not shown:
        print("No crash reports" + (f" for build {number}" if number else "")
              + ": they appear when a tester sends crash feedback from TestFlight.")


def product_kind(code: str) -> str:
    if code.startswith("IA") or code.startswith("FI"):
        return "in-app"
    if code.startswith("7"):
        return "update"
    if code.startswith("3"):
        return "re-download"
    return "download"


def sales(days: int) -> None:
    if os.environ.get("GITHUB_ACTIONS") == "true" and not os.environ.get("ASC_ALLOW_PUBLIC_SALES"):
        sys.exit("Not in Actions: Tenra's Actions logs are public. Run `sales` from a Claude cloud session (docs/asc.md).")
    rows, totals = [], {}
    for offset in range(1, days + 1):
        day = (date.today() - timedelta(days=offset)).isoformat()
        try:
            raw = request("/v1/salesReports?" + urllib.parse.urlencode({
                "filter[frequency]": "DAILY", "filter[reportType]": "SALES", "filter[reportSubType]": "SUMMARY",
                "filter[vendorNumber]": VENDOR_NUMBER, "filter[reportDate]": day, "filter[version]": "1_1",
            }), accept="application/a-gzip")
        except ApiError as error:
            if error.code == 404:
                rows.append([day, "", "", "", "", "no sales or report not ready"])
                continue
            raise
        lines = gzip.decompress(raw).decode("utf-8").splitlines()
        header = lines[0].split("\t")
        col = {name: header.index(name) for name in header}
        for line in lines[1:]:
            f = line.split("\t")
            if len(f) < len(header):
                continue
            units = int(float(f[col["Units"]] or 0))
            proceeds = float(f[col["Developer Proceeds"]] or 0) * units
            currency = f[col["Currency of Proceeds"]]
            kind = product_kind(f[col["Product Type Identifier"]])
            rows.append([day, kind, f[col["SKU"]] or f[col["Title"]], f[col["Country Code"]], units,
                         f"{proceeds:.2f} {currency}" if proceeds else ""])
            if proceeds:
                totals[currency] = totals.get(currency, 0) + proceeds
    table(f"Sales, last {days} days (Apple's daily reports, US Pacific days)",
          ["Day", "Kind", "Product", "Country", "Units", "Proceeds"], rows)
    if totals:
        print("Proceeds: " + ", ".join(f"{amount:.2f} {currency}" for currency, amount in totals.items()))


def main(argv: list[str]) -> None:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return
    command, args = argv[0], argv[1:]

    def option(name: str, default=None):
        return args[args.index(name) + 1] if name in args and args.index(name) + 1 < len(args) else default

    if command == "certificates":
        certificates("--revoke-development" in args, int(option("--keep", 0)), "--apply" in args)
        return
    if command == "sales":
        sales(int(option("--days", 7)))
        return
    app = app_id()
    if command == "status":
        status(app)
    elif command == "builds":
        show_builds(app, int(option("--limit", 15)))
    elif command == "wait-build":
        number = option("--build")
        if not number:
            sys.exit("wait-build needs --build N")
        wait_build(app, number, option("--version"), int(option("--wait", 40)))
    elif command == "prepare-version":
        version = option("--version")
        if not version:
            sys.exit("prepare-version needs --version X.Y")
        prepare_version(app, version, option("--build"), int(option("--wait", 0)))
    elif command == "keywords":
        for locale in option("--locale", "en-US").split(","):
            keywords(app, locale)
    elif command == "metadata":
        metadata(app, option("--version"), "--descriptions" in args)
    elif command == "push-metadata":
        push_metadata(app, "--apply" in args)
    elif command == "custom-pages":
        custom_pages(app)
    elif command == "review-submissions":
        review_submissions(app)
    elif command == "push-custom-pages":
        push_custom_pages(app, "--submit" in args)
    elif command == "push-experiment":
        push_experiment(app, "--submit" in args, "--start" in args, "--stop" in args)
    elif command == "age-rating":
        age_rating(app, "--apply" in args)
    elif command == "push-version-screenshots":
        version = option("--version")
        if not version:
            sys.exit("push-version-screenshots needs --version X.Y")
        locales = option("--locale")
        push_version_screenshots(app, version, locales.split(",") if locales else None)
    elif command == "store-pages":
        store_pages(app, option("--version"))
    elif command == "push-creatives":
        locales = option("--locale")
        push_creatives(app, option("--version"), locales.split(",") if locales else None,
                       "--pages" in args, "--submit" in args)
    elif command == "subscription-prices":
        subscription_prices(app, option("--territory", "KAZ"))
    elif command == "push-price":
        product, price = option("--product"), option("--price")
        if not product or not price:
            sys.exit("push-price needs --product ID --price N [--territory KAZ] [--start YYYY-MM-DD]")
        territory = option("--territory", "KAZ")
        if any(s["attributes"].get("productId") == product for s in subscriptions(app)):
            push_price(app, product, territory, price, option("--start"), "--apply" in args)
        elif option("--start"):
            sys.exit("A one-time purchase's price changes at once: no --start.")
        else:
            push_iap_price(app, product, territory, price, "--apply" in args)
    elif command == "push-iap-multiple":
        push_iap_multiple(app, option("--product", "tenra.pro.lifetime"), option("--of", "tenra.pro.annual"),
                          float(option("--times", 3)), "--apply" in args)
    elif command == "push-tier":
        chosen = option("--territory")
        push_tier(app, option("--monthly", "4.99"), option("--annual", "24.99"), option("--lifetime", "69.99"),
                  chosen.split(",") if chosen else HIGH_TIER, "--apply" in args)
    elif command == "nominations":
        nominations(app)
    elif command == "push-nomination":
        push_nomination(app, "--submit" in args)
    elif command == "retention-messages":
        retention_messages(app)
    elif command == "push-retention-message":
        push_retention_message(app, "--apply" in args)
    elif command == "app-events":
        app_events(app)
    elif command == "push-app-event":
        push_app_event(app, option("--event"), "--apply" in args, "--submit" in args)
    elif command == "iap-prices":
        iap_prices(app, option("--product", "tenra.pro.lifetime"), option("--territory", "KAZ,USA").split(","))
    elif command == "review-notes":
        version = option("--version")
        if not version:
            sys.exit("review-notes needs --version X.Y")
        review_notes(app, version, "--apply" in args)
    elif command == "release-date":
        version = option("--version")
        if not version:
            sys.exit("release-date needs --version X.Y [--on 2027-01-05T09:00+05:00 | --at-once] [--apply]")
        release_date(app, version, option("--on"), "--at-once" in args, "--apply" in args,
                     "--manual" in args)
    elif command == "prepare-review":
        version = option("--version")
        if not version:
            sys.exit("prepare-review needs --version X.Y [--submit]")
        prepare_review(app, version, "--submit" in args, option("--build"))
    elif command == "reviews":
        reviews(app, int(option("--limit", 20)))
    elif command == "availability":
        availability(app)
    elif command == "crashes":
        crashes(app, option("--build"))
    else:
        sys.exit(f"Unknown command {command!r}; see `python3 appstore/asc.py --help`.")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except ApiError as error:
        hint = " (the key's role may not allow this)" if error.code in (401, 403) else ""
        sys.exit(f"App Store Connect API: {error}{hint}")

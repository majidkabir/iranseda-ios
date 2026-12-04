"""Fill the App Store listing of Seda Plus through the App Store Connect API.

  asc_listing.py <screenshots dir>

Sets the version's text, URLs, categories, age rating, price (free), attaches the newest
processed build and uploads the screenshots in <dir>/<display type>/*.png.
It never submits for review and never answers the content-rights question.
Reads ASC_KEY_ID, ASC_ISSUER_ID and the key at $RUNNER_TEMP/AuthKey.p8.
"""
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com"
BUNDLE = "com.majidkabir.iranseda"
LOCALE = "en-US"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}

SUBTITLE = "Persian radio & audiobooks"
PRIVACY_URL = "https://github.com/majidkabir/iranseda-ios/blob/main/docs/PRIVACY.md"
SUPPORT_URL = "https://github.com/majidkabir/iranseda-ios/issues"
MARKETING_URL = "https://github.com/majidkabir/iranseda-ios"
COPYRIGHT = "2026 Majid Ghafouri"
KEYWORDS = "persian,farsi,iran,radio,audiobook,podcast,live radio,ketab,goya,seda,quran,kids stories,poetry"
PROMO = "Live Persian radio, audiobooks and podcasts on iPhone and Apple Watch, with offline downloads."
DESCRIPTION = """Seda Plus is an unofficial, open-source player for the public Iran Seda audio service: live Persian radio, audiobooks, podcasts, music and stories for kids, in a clean right-to-left app.

• Live radio: national and provincial stations, what is on air now, the schedule and an hour-by-hour archive
• Audiobooks and more: every collection, with the writer and narrator of each title
• Search the whole catalogue: titles, writers, narrators and stations
• Keep listening: resume where you stopped, playback speed, sleep timer, lock-screen and AirPlay controls
• Offline: download books and episodes to listen without a connection
• Favourites and history, shared between iPhone and Apple Watch through your iCloud
• Apple Watch app that works without the iPhone, over Wi-Fi or cellular, with Bluetooth headphones or the watch speaker
• Home-screen widget, dark mode and large text

Seda Plus is not made by, or affiliated with, IRIB or Iran Seda. All audio, text and pictures come from their public service and belong to their owners.

The app collects no data: no account, no ads, no tracking.
Source code: github.com/majidkabir/iranseda-ios"""

problems = []


def token():
    key = open(os.path.join(os.environ["RUNNER_TEMP"], "AuthKey.p8")).read()
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def call(method, path, body=None, quiet=False):
    url = path if path.startswith("http") else API + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        if not quiet:
            problems.append(f"{method} {path}: {e.code} {detail[:600]}")
            print("!!", method, path, e.code, detail[:600])
        return None


def one(path):
    r = call("GET", path)
    return (r or {}).get("data") or []


def main():
    shots = sys.argv[1] if len(sys.argv) > 1 else None
    app = one(f"/v1/apps?filter[bundleId]={BUNDLE}")[0]
    app_id = app["id"]
    print("App", app_id, app["attributes"]["name"])

    # The version being prepared (create 1.0 if there is none).
    versions = one(f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=20")
    version = next((v for v in versions if v["attributes"].get("appStoreState") in EDITABLE), None)
    if version is None:
        version = call("POST", "/v1/appStoreVersions", {"data": {
            "type": "appStoreVersions",
            "attributes": {"platform": "IOS", "versionString": "1.0"},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]
    vid = version["id"]
    print("Version", version["attributes"]["versionString"], version["attributes"].get("appStoreState"))
    # Manual release: after Apple approves, it goes live only when you press Release.
    call("PATCH", f"/v1/appStoreVersions/{vid}", {"data": {"type": "appStoreVersions", "id": vid,
         "attributes": {"copyright": COPYRIGHT, "releaseType": "MANUAL"}}})

    # Version text.
    locs = one(f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations")
    loc = next((l for l in locs if l["attributes"]["locale"] == LOCALE), None)
    attrs = {"description": DESCRIPTION, "keywords": KEYWORDS, "supportUrl": SUPPORT_URL,
             "marketingUrl": MARKETING_URL, "promotionalText": PROMO}
    if loc is None:
        loc = call("POST", "/v1/appStoreVersionLocalizations", {"data": {
            "type": "appStoreVersionLocalizations", "attributes": dict(attrs, locale=LOCALE),
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})["data"]
    else:
        call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
             {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}})
    print("Text set")

    # App info: subtitle, privacy URL, categories, age rating.
    infos = one(f"/v1/apps/{app_id}/appInfos")
    info = next((i for i in infos if i["attributes"].get("appStoreState") in EDITABLE or
                 i["attributes"].get("state") in {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED"}), infos[0])
    iid = info["id"]
    call("PATCH", f"/v1/appInfos/{iid}", {"data": {"type": "appInfos", "id": iid, "relationships": {
        "primaryCategory": {"data": {"type": "appCategories", "id": "MUSIC"}},
        "secondaryCategory": {"data": {"type": "appCategories", "id": "BOOKS"}}}}})
    ilocs = one(f"/v1/appInfos/{iid}/appInfoLocalizations")
    iloc = next((l for l in ilocs if l["attributes"]["locale"] == LOCALE), None)
    if iloc:
        call("PATCH", f"/v1/appInfoLocalizations/{iloc['id']}", {"data": {"type": "appInfoLocalizations",
             "id": iloc["id"], "attributes": {"subtitle": SUBTITLE, "privacyPolicyUrl": PRIVACY_URL}}})
    else:
        problems.append(f"No {LOCALE} app info localization")
    print("Categories, subtitle, privacy URL set")

    rating = call("GET", f"/v1/appInfos/{iid}/ageRatingDeclaration")
    if rating and rating.get("data"):
        answer_age_rating(rating["data"])

    # Price: free.
    if call("GET", f"/v1/apps/{app_id}/appPriceSchedule", quiet=True) is None:
        points = one(f"/v1/apps/{app_id}/appPricePoints?filter[territory]=USA&limit=5")
        free = next((p for p in points if float(p["attributes"].get("customerPrice") or 1) == 0), None)
        if free:
            call("POST", "/v1/appPriceSchedules", {
                "data": {"type": "appPriceSchedules", "relationships": {
                    "app": {"data": {"type": "apps", "id": app_id}},
                    "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                    "manualPrices": {"data": [{"type": "appPrices", "id": "${free}"}]}}},
                "included": [{"type": "appPrices", "id": "${free}", "attributes": {"startDate": None},
                              "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}}}]})
            print("Price set to free")
    else:
        print("Price already set")

    # Newest processed build.
    builds = one(f"/v1/builds?filter[app]={app_id}&filter[processingState]=VALID&sort=-uploadedDate&limit=1")
    if builds:
        b = builds[0]
        call("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build", {"data": {"type": "builds", "id": b["id"]}})
        print("Build", b["attributes"]["version"], "attached")

    if shots:
        upload_screenshots(loc["id"], shots)

    print("\nStill needed in App Store Connect (yours to decide):")
    print(" - App Privacy: 'Data Not Collected'")
    print(" - Content rights declaration (third-party content)")
    print(" - App Review contact (name, phone, email) and Submit for Review")
    if problems:
        print("\nProblems:")
        for p in problems:
            print(" -", p)


# The app plays live radio and spoken-word programmes made by someone else: news can mention
# violence, dramas can be tense, health stations talk about medicine. Mild, infrequent for those;
# nothing else (no chat, ads, web browsing, gambling, user content or location).
MILD = {"violenceRealistic", "matureOrSuggestiveThemes", "horrorOrFearThemes", "medicalOrTreatmentInformation"}
SKIP = {"kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride",
        "developerAgeRatingInfoUrl", "gracRatingClassificationNumber"}


def answer_age_rating(r):
    """Apple's form mixes yes/no and level questions and keeps adding new ones, so the
    type of each answer is learned from Apple's own error and the request is sent again."""
    booleans = set()
    for _ in range(6):
        attrs = {}
        for key in r["attributes"]:
            if key in SKIP:
                continue
            if key in booleans:
                attrs[key] = False
            else:
                attrs[key] = "INFREQUENT_OR_MILD" if key in MILD else "NONE"
        req = urllib.request.Request(f"{API}/v1/ageRatingDeclarations/{r['id']}", method="PATCH",
                                     data=json.dumps({"data": {"type": "ageRatingDeclarations", "id": r["id"], "attributes": attrs}}).encode(),
                                     headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
        try:
            urllib.request.urlopen(req).read()
            print("Age rating answered:", json.dumps(attrs))
            return
        except urllib.error.HTTPError as e:
            errors = json.loads(e.read().decode()).get("errors", [])
            learned = {err["source"]["pointer"].rsplit("/", 1)[-1] for err in errors
                       if "BOOLEAN" in err.get("detail", "") and err.get("source")}
            if not learned - booleans:
                problems.append("Age rating: " + "; ".join(err.get("detail", "") for err in errors))
                return
            booleans |= learned


def upload_screenshots(loc_id, root):
    sets = {s["attributes"]["screenshotDisplayType"]: s for s in
            one(f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets")}
    for display in sorted(os.listdir(root)):
        files = sorted(f for f in os.listdir(os.path.join(root, display)) if f.endswith(".png"))
        if not files:
            continue
        shot_set = sets.get(display)
        if shot_set is None:
            made = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                        "attributes": {"screenshotDisplayType": display},
                        "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc_id}}}}})
            if not made:
                continue
            shot_set = made["data"]
        # Replace what was there, so running again is safe.
        for old in one(f"/v1/appScreenshotSets/{shot_set['id']}/appScreenshots"):
            call("DELETE", f"/v1/appScreenshots/{old['id']}")
        for name in files:
            path = os.path.join(root, display, name)
            blob = open(path, "rb").read()
            made = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
                        "attributes": {"fileName": name, "fileSize": len(blob)},
                        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": shot_set["id"]}}}}})
            if not made:
                continue
            shot = made["data"]
            for op in shot["attributes"]["uploadOperations"]:
                part = blob[op["offset"]:op["offset"] + op["length"]]
                headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
                urllib.request.urlopen(urllib.request.Request(op["url"], data=part, method=op["method"], headers=headers)).read()
            call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
                 "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(blob).hexdigest()}}})
            print("Uploaded", display, name)


if __name__ == "__main__":
    main()

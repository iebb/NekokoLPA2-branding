import base64
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shlex
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen
from zipfile import ZipFile


APP = Path(__file__).resolve().parents[1] / "NekokoLPA2"
TARGET = os.environ["APPLE_TARGET"]
PRO_ID = "6851485891"
APP_ID, BUNDLE_ID, PLATFORM, FLAVOR = {
    "NEKOKO_IOS": (PRO_ID, "ee.nekoko.nlpa.pro", "IOS", "std"),
    "NEKOKO_MACOS": (PRO_ID, "ee.nekoko.nlpa.pro", "MAC_OS", "std"),
    "LITE_IOS": ("6757540723", "ee.nekoko.nlpa2", "IOS", "lite"),
    "LITE_MACOS": ("6757540723", "ee.nekoko.nlpa2", "MAC_OS", "lite"),
    "ESIM9_IOS": ("6746965678", "com.9esim.nlpa", "IOS", "esim9"),
}[TARGET]
IS_MAC = PLATFORM == "MAC_OS"
ENDPOINT = os.environ["GM_PSK_URL"]
WORK = Path(os.environ["RUNNER_TEMP"]) / "apple-release"
ARCHIVE = WORK / "Runner.xcarchive" if IS_MAC else APP / "build/ios/archive/Runner.xcarchive"
EXPORT = WORK / "export"
VERSION, BUILD = re.search(
    r"^version:\s+(\d+\.\d+\.\d+)\+(\d+)$", (APP / "pubspec.yaml").read_text(), re.M
).groups()


def run(*args, **kwargs):
    return subprocess.run(args, cwd=APP, check=True, **kwargs)


def output(*args):
    return run(*args, stdout=subprocess.PIPE).stdout


MIN_SDK = 27
SDK = "macosx" if IS_MAC else "iphoneos"


def sdk_version(name):
    match = re.fullmatch(rf"{SDK}(\d+(?:\.\d+)*)", name)
    if not match or int(match[1].split(".")[0]) < MIN_SDK:
        raise SystemExit(f"Expected {SDK} SDK {MIN_SDK} or later, got {name!r}")
    return tuple(map(int, match[1].split(".")))


def newest_xcode(applications):
    candidates = {}
    for entry in applications.glob("Xcode*.app"):
        # Hosted images may alias Xcode_27.x.app to a beta or release candidate.
        app = entry.resolve()
        if not re.fullmatch(r"Xcode(?:[_-]\d+(?:\.\d+)*)?\.app", app.name):
            continue
        info = app / "Contents/Info.plist"
        if not info.is_file() or not (app / "Contents/Developer").is_dir():
            continue
        version = plistlib.loads(info.read_bytes()).get("CFBundleShortVersionString", "")
        if re.fullmatch(r"\d+(?:\.\d+)*", version):
            candidates[app] = tuple(map(int, version.split(".")))
    if not candidates or max(candidates.values())[0] < MIN_SDK:
        raise SystemExit(f"No stable Xcode {MIN_SDK} or newer installed")
    return max(candidates, key=candidates.get) / "Contents/Developer"


def select_sdk():
    developer = newest_xcode(Path("/Applications"))
    os.environ["DEVELOPER_DIR"] = str(developer)
    run("xcodebuild", "-version")
    name = SDK + output("xcrun", "--sdk", SDK, "--show-sdk-version").decode().strip()
    sdk_version(name)
    print(f"Selected {developer} with {name}", flush=True)
    with Path(os.environ["GITHUB_ENV"]).open("a") as env:
        print(f"DEVELOPER_DIR={developer}", file=env)
        print(f"APPLE_DEVICE_SDK={name}", file=env)


def check_package_sdk(info):
    name = info.get("DTSDKName", "")
    version = sdk_version(name)
    expected = os.environ.get("APPLE_DEVICE_SDK")
    if expected and version != sdk_version(expected):
        raise SystemExit(f"Package SDK {name} does not match selected SDK {expected}")
    print(f"Verified package SDK {name}", flush=True)


def build_archive():
    WORK.mkdir(parents=True, exist_ok=True)
    flavor = json.loads((APP / "scripts/flavors.json").read_text())[FLAVOR]
    if flavor["bundle_id"] != BUNDLE_ID:
        raise SystemExit(f"Unexpected Apple bundle ID for {TARGET}")
    run("python3", "scripts/prepare_flavor.py", FLAVOR)
    defines = [f"--dart-define=APP_VARIANT={FLAVOR}", f"--dart-define=GM_PSK_URL={ENDPOINT}"]
    if FLAVOR == "esim9":
        defines.append("--dart-define=ESIM9_BUILD=true")
    if FLAVOR == "lite":
        defines.append("--dart-define=LITE_BUILD=true")
    # The lite edition has no Wi-Fi calling engine to build.
    if not IS_MAC and FLAVOR == "std":
        module = re.search(
            r"^\s+golang.org/x/mobile (v\S+)", (APP / "mobilecore/go.mod").read_text(), re.M
        )[1]
        tools = WORK / "bin"
        os.environ["GOBIN"] = str(tools)
        os.environ["PATH"] = str(tools) + os.pathsep + os.environ["PATH"]
        run("go", "install", f"golang.org/x/mobile/cmd/gomobile@{module}",
            f"golang.org/x/mobile/cmd/gobind@{module}")
        run("bash", "scripts/build_ios_vowifi.sh", "--framework-only")
    run("flutter", "pub", "get")
    if not IS_MAC:
        run("bash", "-c", "cd ios && pod install")
        run("flutter", "build", "ipa", "--release", "--no-pub", "--no-codesign", *defines)
        return
    run("flutter", "build", "macos", "--release", "--no-pub", "--config-only", *defines)
    run("xcodebuild", "-workspace", "macos/Runner.xcworkspace", "-scheme", "Runner",
        "-configuration", "Release", "-destination", "generic/platform=macOS",
        "-archivePath", str(ARCHIVE), "CODE_SIGNING_ALLOWED=NO", "archive")
    app, = (ARCHIVE / "Products/Applications").glob("*.app")
    run("codesign", "--force", "--deep", "--sign", "-", str(app))
    run("codesign", "--force", "--sign", "-", "--entitlements",
        "macos/Runner/Release.entitlements", str(app))


def credentials():
    value = os.environ.pop("APPLE_CREDENTIALS", "")
    if not value:
        raise SystemExit(f"GitHub Actions secret APPLE_{TARGET} is missing")
    config = json.loads(value)
    if os.environ.get("GITHUB_ACTIONS") == "true":
        for name in ("key_id", "issuer_id", "p12_password"):
            print(f"::add-mask::{config[name]}", flush=True)
    return config


def write_key(config, directory):
    key = directory / f"AuthKey_{config['key_id']}.p8"
    key.write_bytes(base64.b64decode(config["key_p8"]))
    return key


def export_package(config):
    with tempfile.TemporaryDirectory(dir=WORK) as scratch:
        directory = Path(scratch)
        key = write_key(config, directory)
        chain = str(directory / "signing.keychain-db")
        password = secrets.token_hex(24)
        previous = shlex.split(output("security", "list-keychains", "-d", "user").decode())
        # Xcode manages profiles for Kosmoneko using the team's API key.
        # The older credentials also contain a profile for the former app.
        team = json.loads((APP / "scripts/flavors.json").read_text())[FLAVOR]["development_team"]
        installed = None
        if FLAVOR == "esim9":
            profile_data = base64.b64decode(config["profile"])
            source = directory / "app.mobileprovision"
            source.write_bytes(profile_data)
            profile = plistlib.loads(output("security", "cms", "-D", "-i", str(source)))
            profile_app = profile["Entitlements"]["application-identifier"]
            if profile_app != f"{team}.{BUNDLE_ID}":
                raise SystemExit(f"Provisioning profile belongs to {profile_app}")
            profiles = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
            profiles.mkdir(parents=True, exist_ok=True)
            installed = profiles / f"{profile['UUID']}.mobileprovision"
        run("security", "create-keychain", "-p", password, chain)
        try:
            run("security", "unlock-keychain", "-p", password, chain)
            run("security", "set-keychain-settings", "-lut", "3600", chain)
            for identity in ("distribution", "installer") if IS_MAC else ("distribution",):
                cert = directory / f"{identity}.p12"
                cert.write_bytes(base64.b64decode(config[identity]))
                run("security", "import", str(cert), "-k", chain, "-f", "pkcs12",
                    "-P", config["p12_password"], "-T", "/usr/bin/codesign",
                    "-T", "/usr/bin/productbuild")
            run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:",
                "-s", "-k", password, chain, stdout=subprocess.DEVNULL)
            run("security", "list-keychains", "-d", "user", "-s", chain, *previous)
            if installed:
                installed.write_bytes(profile_data)
            options = {
                "method": "app-store-connect",
                "teamID": team,
                "manageAppVersionAndBuildNumber": False,
                "uploadSymbols": False,
            }
            if FLAVOR == "esim9":
                options.update(
                    signingStyle="manual", signingCertificate="Apple Distribution",
                    provisioningProfiles={BUNDLE_ID: profile["Name"]},
                )
            else:
                options["signingStyle"] = "automatic"
            export_options = directory / "ExportOptions.plist"
            export_options.write_bytes(plistlib.dumps(options))
            run("xcodebuild", "-exportArchive", "-archivePath", str(ARCHIVE),
                "-exportPath", str(EXPORT), "-exportOptionsPlist", str(export_options),
                "-allowProvisioningUpdates", "-authenticationKeyPath", str(key),
                "-authenticationKeyID", config["key_id"],
                "-authenticationKeyIssuerID", config["issuer_id"])
        finally:
            if installed:
                installed.unlink(missing_ok=True)
            run("security", "list-keychains", "-d", "user", "-s", *previous)
            run("security", "delete-keychain", chain)
    verify_package()


def check_readable(app):
    """Fail on files the App Store rejects as readable only by root (90255)."""
    for path in (app, *app.rglob("*")):
        if path.is_symlink():
            continue
        needed = 0o005 if path.is_dir() else 0o004
        if path.stat().st_mode & needed != needed:
            raise SystemExit(f"Only root could read {path.relative_to(app.parent)}")


def verify_package():
    package, = EXPORT.glob("*.pkg" if IS_MAC else "*.ipa")
    if IS_MAC:
        with tempfile.TemporaryDirectory(dir=WORK) as scratch:
            directory = Path(scratch)
            expanded = directory / "expanded"
            run("pkgutil", "--expand-full", str(package), str(expanded))
            app, = expanded.glob("**/*.app")
            check_readable(app)
            info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
            if FLAVOR in {"std", "lite"} and app.stem != info["CFBundleName"]:
                raise SystemExit(f"Unexpected Mac app filename {app.name}")
            caps = plistlib.loads(output("codesign", "-d", "--entitlements", ":-", str(app)))
            if caps.get("com.apple.security.app-sandbox") is not True:
                raise SystemExit("The Mac App Store package is missing App Sandbox")
            binary = app / "Contents/Frameworks/App.framework/Versions/A/App"
            for arch in ("arm64", "x86_64"):
                thin = directory / arch
                run("lipo", str(binary), "-thin", arch, "-output", str(thin))
                if ENDPOINT.encode() not in thin.read_bytes():
                    raise SystemExit(f"The {arch} binary is missing the PSK endpoint")
    else:
        with ZipFile(package) as ipa:
            plist, = [name for name in ipa.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name)]
            binary, = [name for name in ipa.namelist() if name.endswith("/App.framework/App")]
            info = plistlib.loads(ipa.read(plist))
            if ENDPOINT.encode() not in ipa.read(binary):
                raise SystemExit("The iOS binary is missing the PSK endpoint")
            if FLAVOR != "std" and ("NSMicrophoneUsageDescription" in info or any(
                    "/Frameworks/proletarius_vowifi.framework/" in name for name in ipa.namelist())):
                raise SystemExit("The lite package still carries Wi-Fi calling")
    check_package_sdk(info)
    identity = (info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"])
    if identity != (BUNDLE_ID, VERSION, BUILD):
        raise SystemExit(f"Unexpected package identity {identity}")
    print(f"Verified {BUNDLE_ID} {VERSION} ({BUILD}) and the PSK endpoint.", flush=True)
    return package


class AppStore:
    def __init__(self, config):
        self.config = config

    def request(self, path, method="GET", query=None, payload=None):
        import jwt

        now = int(time.time())
        token = jwt.encode(
            {"iss": self.config["issuer_id"], "iat": now, "exp": now + 600,
             "aud": "appstoreconnect-v1"},
            base64.b64decode(self.config["key_p8"]), algorithm="ES256",
            headers={"kid": self.config["key_id"]},
        )
        address = f"https://api.appstoreconnect.apple.com/v1/{path}"
        if query:
            address += "?" + urlencode(query)
        request = Request(
            address, method=method, headers={"Authorization": f"Bearer {token}",
                                             "Content-Type": "application/json"},
            data=json.dumps(payload).encode() if payload is not None else None,
        )
        try:
            with urlopen(request, timeout=30) as response:
                body = response.read()
        except HTTPError as exc:
            errors = json.load(exc).get("errors", [])
            detail = "; ".join(error.get("detail") or error.get("title", "") for error in errors)
            raise SystemExit(f"App Store Connect {method} {path} failed ({exc.code}): {detail}")
        return json.loads(body) if body else {}

    def resource(self, path, method, data):
        return self.request(path, method, payload={"data": data}).get("data")

    def upload_received(self):
        # Apple can accept the binary long before it appears under /builds.
        uploads = self.request(f"apps/{APP_ID}/buildUploads", query={"limit": 200})["data"]
        for upload in uploads:
            attrs = upload["attributes"]
            if (attrs["platform"], attrs["cfBundleShortVersionString"],
                    attrs["cfBundleVersion"]) != (PLATFORM, VERSION, BUILD):
                continue
            state = attrs["state"]["state"]
            if state in {"PROCESSING", "COMPLETE"}:
                return True
            if attrs.get("uploadedDate"):
                raise SystemExit(f"Apple received build {BUILD} but reports {state}")
        return False

    def find_build(self):
        response = self.request("builds", query={
            "filter[app]": APP_ID, "filter[version]": BUILD, "include": "preReleaseVersion",
        })
        trains = {
            item["id"] for item in response.get("included", [])
            if item["type"] == "preReleaseVersions"
            and item["attributes"]["version"] == VERSION
            and item["attributes"]["platform"] == PLATFORM
        }
        matches = [
            build for build in response["data"]
            if build["relationships"]["preReleaseVersion"]["data"]["id"] in trains
        ]
        if len(matches) > 1:
            raise SystemExit("More than one matching App Store build")
        return matches[0] if matches else None

    def names(self):
        """The App Store name in each locale, as the next version will show it."""
        infos = self.request(f"apps/{APP_ID}/appInfos")["data"]
        info = next((item for item in infos
                     if item["attributes"]["state"] != "READY_FOR_DISTRIBUTION"), infos[0])
        locales = self.request(f"appInfos/{info['id']}/appInfoLocalizations",
                               query={"limit": 200})["data"]
        return {item["attributes"]["locale"]: item["attributes"]["name"] for item in locales}

    def submit(self, build, notes):
        versions = self.request(f"apps/{APP_ID}/appStoreVersions", query={
            "filter[platform]": PLATFORM, "limit": 100,
        })["data"]
        version = next((item for item in versions if item["attributes"]["versionString"] == VERSION), None)
        if version is None:
            live = next((item for item in versions if item["attributes"]["appVersionState"] ==
                         "READY_FOR_DISTRIBUTION"), None)
            if live is None:
                raise SystemExit("A previous version is required to inherit the App Store listing")
            version = self.resource("appStoreVersions", "POST", {
                "type": "appStoreVersions",
                "attributes": {"platform": PLATFORM, "versionString": VERSION,
                               "releaseType": live["attributes"]["releaseType"]},
                "relationships": {"app": relationship("apps", APP_ID)},
            })
        version_path = f"appStoreVersions/{version['id']}"
        state = version["attributes"]["appVersionState"]
        if state in {"WAITING_FOR_REVIEW", "IN_REVIEW", "READY_FOR_DISTRIBUTION",
                     "PENDING_DEVELOPER_RELEASE", "PENDING_APPLE_RELEASE"}:
            attached = self.request(f"{version_path}/build")["data"]
            if attached and attached["id"] == build["id"]:
                print(f"Version {VERSION} (build {BUILD}) is {state}.")
                return
            raise SystemExit(f"Version {VERSION} is {state} with a different build")
        if state not in {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"}:
            raise SystemExit(f"Version {VERSION} cannot be edited in state {state}")

        localizations = self.request(f"{version_path}/appStoreVersionLocalizations",
                                     query={"limit": 200})["data"]
        names = self.names() if TARGET.startswith("NEKOKO") else {}
        # Apple only accepts What's New for updates.
        is_update = any(item["attributes"]["appVersionState"] == "READY_FOR_DISTRIBUTION"
                        for item in versions)
        for locale in localizations:
            attributes = {"whatsNew": notes} if is_update else {}
            current = locale["attributes"].get("keywords")
            keywords = searchable_keywords(current, names.get(locale["attributes"]["locale"]))
            if keywords != current:
                attributes["keywords"] = keywords
            if not attributes:
                continue
            self.resource(f"appStoreVersionLocalizations/{locale['id']}", "PATCH", {
                "type": "appStoreVersionLocalizations", "id": locale["id"],
                "attributes": attributes,
            })
        review = self.request(f"{version_path}/appStoreReviewDetail")["data"]
        contact_fields = ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")
        if any(not review["attributes"].get(field) for field in contact_fields):
            beta = self.request(f"apps/{APP_ID}/betaAppReviewDetail")["data"]["attributes"]
            contact = {field: beta.get(field) for field in contact_fields}
            if any(not value for value in contact.values()):
                raise SystemExit("App Store Connect review contact is incomplete")
            self.resource(f"appStoreReviewDetails/{review['id']}", "PATCH", {
                "type": "appStoreReviewDetails", "id": review["id"], "attributes": contact,
            })
        self.request(f"{version_path}/relationships/build", "PATCH",
                     payload=relationship("builds", build["id"]))

        submissions = [
            item for item in self.request(f"apps/{APP_ID}/reviewSubmissions", query={
                "filter[platform]": PLATFORM, "limit": 200,
            })["data"] if item["attributes"]["state"] == "READY_FOR_REVIEW"
        ]
        if len(submissions) > 1:
            raise SystemExit("More than one editable review submission exists")
        submission = submissions[0] if submissions else self.resource("reviewSubmissions", "POST", {
            "type": "reviewSubmissions", "attributes": {"platform": PLATFORM},
            "relationships": {"app": relationship("apps", APP_ID)},
        })
        submission_id = submission["id"]
        path = f"reviewSubmissions/{submission_id}"
        items = self.request(f"{path}/items", query={"include": "appStoreVersion"})["data"]
        version_link = relationship("appStoreVersions", version["id"])
        if items:
            item_version = items[0]["relationships"].get("appStoreVersion", {}).get("data")
            if len(items) != 1 or item_version != version_link["data"]:
                raise SystemExit("Existing review submission contains another item")
        else:
            self.resource("reviewSubmissionItems", "POST", {
                "type": "reviewSubmissionItems",
                "relationships": {"reviewSubmission": relationship("reviewSubmissions", submission_id),
                                  "appStoreVersion": version_link},
            })
        submitted = self.resource(path, "PATCH", {
            "type": "reviewSubmissions", "id": submission_id, "attributes": {"submitted": True},
        })
        print(f"Version {VERSION} (build {BUILD}) review state: {submitted['attributes']['state']}")


def searchable_keywords(keywords, name):
    """Keep people who search for NekokoLPA finding an app whose name lacks it."""
    words = [word.strip() for word in (keywords or "").split(",") if word.strip()]
    if not name or any("nekokolpa" in text.lower() for text in (name, *words)):
        return keywords
    updated = ",".join(["NekokoLPA", *words])
    if len(updated) > 100:
        print(f"::warning::No room for NekokoLPA in the App Store keywords: {keywords}")
        return keywords
    return updated


def relationship(kind, identifier):
    return {"data": {"type": kind, "id": identifier}}


def publish(config, action):
    notes = os.environ.get("WHATS_NEW", "").strip()
    if action in {"submit", "submit_existing"} and not notes:
        raise SystemExit("Release notes are required for submission")
    package = None if action == "submit_existing" else verify_package()
    api = AppStore(config)
    app = api.request(f"apps/{APP_ID}")["data"]["attributes"]
    if app["bundleId"] != BUNDLE_ID:
        raise SystemExit("App Store Connect bundle ID does not match the package")
    if FLAVOR == "lite":
        live = api.request(f"apps/{PRO_ID}/appStoreVersions", query={
            "filter[platform]": PLATFORM, "limit": 100,
        })["data"]
        if not any(v["attributes"]["appVersionState"] == "READY_FOR_DISTRIBUTION" for v in live):
            raise SystemExit("Wait for NLPA Pro to be released before uploading Lite")
    build = api.find_build()
    if build and build["attributes"]["processingState"] not in {"VALID", "PROCESSING"}:
        raise SystemExit(f"Build {BUILD} processing state: {build['attributes']['processingState']}")
    if build is None and not api.upload_received():
        if package is None:
            raise SystemExit(f"Apple has no upload of {VERSION} ({BUILD}) for {PLATFORM}")
        with tempfile.TemporaryDirectory(dir=WORK) as scratch:
            write_key(config, Path(scratch))
            run("xcrun", "altool", "--upload-app", "--type", "macos" if IS_MAC else "ios",
                "-f", str(package), "--apiKey", config["key_id"], "--apiIssuer", config["issuer_id"],
                env={**os.environ, "API_PRIVATE_KEYS_DIR": scratch})
    if action == "upload":
        print(f"Build {BUILD} delivered to App Store Connect.")
        return
    for attempt in range(100 if action == "submit_existing" else 40):
        if attempt:
            time.sleep(30)
        build = api.find_build()
        if build is None or build["attributes"]["processingState"] == "PROCESSING":
            continue
        if build["attributes"]["processingState"] != "VALID":
            raise SystemExit(f"Build {BUILD} processing state: {build['attributes']['processingState']}")
        if build["attributes"].get("usesNonExemptEncryption") is None:
            raise SystemExit(f"Build {BUILD} needs an export compliance declaration")
        api.submit(build, notes)
        return
    raise SystemExit(f"App Store Connect is still processing build {BUILD}. Use submit_existing to resume without uploading.")


if __name__ == "__main__":
    # Packaged files keep their modes, and the Mac App Store refuses any that
    # only root can read. Keys are safe in TemporaryDirectory, which is 0700.
    os.umask(0o022)
    action = sys.argv[1]
    if action == "select_sdk":
        select_sdk()
    elif action == "build":
        build_archive()
    elif action == "export":
        export_package(credentials())
    elif action in {"upload", "submit", "submit_existing"}:
        publish(credentials(), action)
    else:
        raise SystemExit(f"Unknown action {action}")

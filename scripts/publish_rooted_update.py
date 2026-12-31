"""Publish the Magisk ZIP size with the signing identity of its embedded APK."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from urllib.request import Request, urlopen
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "NekokoLPA2/scripts"))
from package_rooted_android import APP_PATH
from publish_update_feeds import FEED, REPOSITORY, api
from update_config_json import get_apk_signature, metadata, publish


def module_entry(archive, version, build):
    url = f"https://github.com/{REPOSITORY}/releases/download/v{version}%2B{build}/{archive.name}"
    with tempfile.TemporaryDirectory() as tmp, ZipFile(archive) as module:
        props = module.read("module.prop").decode().splitlines()
        if f"version=v{version}" not in props or f"versionCode={build}" not in props:
            raise ValueError("Magisk module version does not match the release")
        apk = Path(tmp) / "NekokoLPA.apk"
        with module.open(APP_PATH) as source, apk.open("wb") as output:
            shutil.copyfileobj(source, output)
        signatures = get_apk_signature(apk)
    return metadata("android", "privileged", version, build, url, signatures, archive.stat().st_size)


def repair_size(entry, feed):
    # Only change the size of the exact download already being offered.
    old = feed["android"][entry["identifier"]]
    data = entry["data"]
    for key in ("version", "build", "download_url", "signatures"):
        if old[key] != data[key]:
            raise ValueError(f"Refusing to change {key} of an existing release")
    if old.get("file_size") != data["file_size"]:
        publish({**entry, "data": {**old, "file_size": data["file_size"]}})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("version")
    parser.add_argument("--repair-size", action="store_true")
    args = parser.parse_args()
    version, build = args.version.split("+")
    suffix = f"{version}-{build}"
    filename = f"ee.nekoko.nlpa2-{suffix}.magisk.zip"
    if not args.repair_size:
        archive = ROOT / "release" / f"v{suffix}" / filename
        publish(module_entry(archive, version, build))
        return

    release = api("releases/latest")
    tag = f"v{args.version}"
    if release["tag_name"] != tag:
        raise ValueError("Only the latest stable release can be repaired")
    asset, = [a for a in release["assets"] if a["name"] == filename and a["state"] == "uploaded"]
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["gh", "release", "download", tag, "-R", REPOSITORY,
                        "--pattern", filename, "--dir", tmp], check=True)
        archive = Path(tmp) / filename
        with archive.open("rb") as file:
            digest = hashlib.file_digest(file, "sha256").hexdigest()
        if asset["digest"] != f"sha256:{digest}" or asset["size"] != archive.stat().st_size:
            raise ValueError("Published Magisk ZIP does not match GitHub")
        entry = module_entry(archive, version, build)
    with urlopen(Request(FEED, headers={"User-Agent": "Mozilla/5.0"}), timeout=30) as response:
        repair_size(entry, json.load(response))


if __name__ == "__main__":
    main()

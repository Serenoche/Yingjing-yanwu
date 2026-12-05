"""Attach the verified installer revision to the existing public 2.2.2 release."""

import json
import os
from pathlib import Path
import sys
import time
from zipfile import ZipFile

import publish_release_v2_2_2 as github
from repack_installer_v2_2_2_r2 import BASE_NAME, BASE_SHA, MANIFEST_NAME, ROOT, SOURCE_COMMIT, SUMS_NAME, ZIP_NAME, digest, read_package


RELEASE_ID = 470214146
MANIFEST_SHA = "204ac31eabbd0715a20697ed6428cc57929b8a37040e47086b07a3f6d2de4845"
RELEASE_PATH = github.PREFIX + f"/releases/{RELEASE_ID}"
PUBLIC = f"https://github.com/{github.REPOSITORY}"
DOWNLOAD = PUBLIC + f"/releases/download/{github.TAG}/"
MARKER = f"<!-- yingjing-yanwu-installer-r2:source={SOURCE_COMMIT} -->"


def reviewed_assets(folder):
    archive = folder / ZIP_NAME
    read_package(archive)
    with ZipFile(archive) as package:
        github.require(digest(package.read(ROOT + MANIFEST_NAME)) == MANIFEST_SHA,
                       "Package inventory differs from the Windows-tested build")
    package = archive.read_bytes()
    sums = (folder / SUMS_NAME).read_bytes()
    github.require(sums == f"{digest(package)}  {ZIP_NAME}\n".encode(), "ZIP checksum file differs")
    return (github.Asset(ZIP_NAME, len(package), digest(package), "application/zip", local=package),
            github.Asset(SUMS_NAME, len(sums), digest(sums), "text/plain", local=sums))


def publish(api, assets):
    github.tag_pin(api, required=True)
    release = api.request("GET", RELEASE_PATH)
    github.release_pin(release, None, False)
    github.require(release["id"] == RELEASE_ID and release.get("immutable") is not True,
                   "The published release does not accept additional assets")
    remotes = {asset["name"]: asset for asset in github.list_pages(api, RELEASE_PATH + "/assets")}
    github.require(remotes.get(BASE_NAME, {}).get("digest") == "sha256:" + BASE_SHA,
                   "Original release asset differs")

    for asset in assets:
        github.SPECS[asset.name] = None  # Extend the upload URL allowlist for this revision.
        uploaded = remotes.get(asset.name)
        if uploaded is None:
            uploaded = api.request("POST", github.upload_url(release, asset.name),
                                   raw=asset.local, media=asset.content_type)
            for _ in range(3):
                if uploaded.get("digest"):
                    break
                time.sleep(1)
                uploaded = api.request("GET", github.PREFIX + f"/releases/assets/{github.positive_id(uploaded['id'])}")
        github.asset_pin(uploaded, asset)

    addendum = (
        f"{MARKER}\n\n## 2.2.2 安装包修订 R2\n\n"
        f"**[下载新版 2.2.2 Windows 安装包]({DOWNLOAD + ZIP_NAME})** · "
        f"[SHA-256 校验值]({DOWNLOAD + SUMS_NAME})\n\n"
        "修复 Windows 8.3 短路径与长路径混用时，安装、升级或中断恢复可能提示 `RECOVERY_UNSAFE` 的问题。"
        "已正常安装 2.2.2 的玩家可以继续使用当前版本。原 Windows ZIP 为初版安装包。\n\n"
        f"Installer R2 fixes Windows short-path handling for installation, upgrades and recovery. "
        f"[Installer source]({PUBLIC}/commit/{SOURCE_COMMIT})\n\n---\n\n"
    )
    current = api.request("GET", RELEASE_PATH)
    github.release_pin(current, None, False)
    body = current["body"] or ""
    if not body.startswith(addendum):
        github.require(MARKER not in body, "Revision note exists with different text")
        current = api.request("PATCH", RELEASE_PATH, body={"body": addendum + body})
    github.release_pin(current, None, False)
    github.require(current["body"].startswith(addendum), "Release notes were not updated")
    published = {asset["name"]: asset for asset in github.list_pages(api, RELEASE_PATH + "/assets")}
    for asset in assets:
        github.asset_pin(published[asset.name], asset)
    print(json.dumps({"releaseId": RELEASE_ID, "tag": github.TAG,
                      "assets": {asset.name: {"id": published[asset.name]["id"], "sha256": asset.sha256}
                                 for asset in assets}}))


if __name__ == "__main__":
    github.require(os.environ.get("GITHUB_REPOSITORY") == github.REPOSITORY
                   and os.environ.get("GITHUB_REF") == github.BRANCH
                   and os.environ.get("GITHUB_EVENT_NAME") == "push", "Unexpected publishing event")
    publish(github.GitHub(os.environ.get("GITHUB_TOKEN", "")), reviewed_assets(Path(sys.argv[1])))

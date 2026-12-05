"""Retire the superseded installer assets from the existing 2.2.2 release."""

import json
import os
from urllib.request import Request

import publish_release_v2_2_2 as github
from publish_installer_v2_2_2_r2 import DOWNLOAD, MARKER, RELEASE_ID, RELEASE_PATH
from repack_installer_v2_2_2_r2 import BASE_NAME, SUMS_NAME, ZIP_NAME


RETIRED = (BASE_NAME, "SHA256SUMS.txt")
CURRENT = {
    ZIP_NAME: (836251178, "b1cc195f80846df7ce41f7290da5bacf30e7b02f50a7bf71e60e18216376cef5"),
    SUMS_NAME: (836251284, "edeb707a45370fdf7d24d98a1f0175bb04a336e335d517aedf63332cb7ff2edf"),
}
OLD_NOTE = "原 Windows ZIP 为初版安装包。"


class ReleaseAssets(github.GitHub):
    def delete_asset(self, asset_id):
        url = "https://api.github.com" + github.PREFIX + f"/releases/assets/{github.positive_id(asset_id)}"
        request = Request(url, method="DELETE", headers={
            "Authorization": "Bearer " + self.token,
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "yingjing-yanwu-retire-222-installer-r1",
        })
        with self.opener.open(request, timeout=30) as response:
            github.require(response.status == 204, "Unexpected response when retiring an asset")


def checked_release(api):
    release = api.request("GET", RELEASE_PATH)
    github.release_pin(release, None, False)
    github.require(release["id"] == RELEASE_ID and release.get("immutable") is not True,
                   "Release differs or is immutable")
    body = release["body"] or ""
    github.require(MARKER in body and all(DOWNLOAD + name in body for name in CURRENT),
                   "The published notes do not point to R2")
    return body


def checked_assets(api):
    items = github.list_pages(api, RELEASE_PATH + "/assets")
    rows = {item["name"]: item for item in items}
    github.require(len(rows) == len(items), "Duplicate release asset names")
    for name, (asset_id, digest) in CURRENT.items():
        row = rows.get(name, {})
        github.require(row.get("id") == asset_id and row.get("digest") == "sha256:" + digest
                       and row.get("state") == "uploaded", f"R2 asset does not match: {name}")
    for name in RETIRED:
        if name in rows:
            size, digest, media, _ = github.SPECS[name]
            github.asset_pin(rows[name], github.Asset(name, size, digest, media))
    return rows


def retire(api):
    github.tag_pin(api, required=True)
    checked_release(api)
    before = checked_assets(api)
    removed = []
    for name in RETIRED:
        if name in before:
            api.delete_asset(before[name]["id"])
            removed.append(name)
    body = checked_release(api)
    if OLD_NOTE in body:
        api.request("PATCH", RELEASE_PATH, body={"body": body.replace(OLD_NOTE, "", 1)})
    after = checked_assets(api)
    github.require(not any(name in after for name in RETIRED), "A superseded asset is still present")
    github.require({row["id"] for row in after.values()} ==
                   {row["id"] for name, row in before.items() if name not in RETIRED},
                   "A non-retired asset changed")
    github.require(OLD_NOTE not in checked_release(api), "Release notes still mention the old installer")
    print(json.dumps({"releaseId": RELEASE_ID, "removed": removed, "downloads": sorted(after)}))


if __name__ == "__main__":
    github.require(os.environ.get("GITHUB_REPOSITORY") == github.REPOSITORY
                   and os.environ.get("GITHUB_EVENT_NAME") == "push"
                   and os.environ.get("GITHUB_REF") == github.BRANCH, "Unexpected publishing event")
    retire(ReleaseAssets(os.environ.get("GITHUB_TOKEN", "")))

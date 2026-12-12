"""One-release publisher. Fixed repository, source, assets and official API only."""
from __future__ import annotations

import base64
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

REPOSITORY = "Serenoche/Yingjing-yanwu"
BRANCH = "refs/heads/release/publish-v2.3.0"
SOURCE = "aafb79d9d0c74aae24b3cb1bb0f7f20233b4ce74"
TAG = "v2.3.0"
TITLE = "影境演武 v2.3.0"
PREFIX = "/repos/" + REPOSITORY
SPECS = {
    'yingjing-yanwu-v2.3.0-windows-x64.zip': (41466005, 'ec62692cecd7ffa7d956c72854b6aa9d0ff7b1a7d905116e3d424bd151cbf73a', 'application/zip', None),
    'ReleaseNotes-v2.3.0.md': (5158, '513c963d043943efcc60777545bf078c0d919d750d01d6df5c8c2efe09933a88', 'text/markdown', 'docs/releases/v2.3.0.md'),
    'SHA256SUMS.txt': (193, '7e21c4ae5c6addc68d95d085c934c593254bb630bf3f1d265a59092feab6a882', 'text/plain', 'docs/releases/v2.3.0-SHA256SUMS.txt'),
}


class PublicationError(RuntimeError):
    pass


def require(condition, message):
    if not condition:
        raise PublicationError(message)


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def git_blob_sha(raw):
    return hashlib.sha1(f"blob {len(raw)}\0".encode("ascii") + raw).hexdigest()


def pinned_text(raw, size, expected_sha):
    # Checkout may apply .gitattributes eol=lf. Recover only an exact approved
    # byte representation; uploaded bytes still match the original asset hash.
    lf = raw.replace(b"\r\n", b"\n")
    for candidate in (raw, lf, lf.replace(b"\n", b"\r\n")):
        if len(candidate) == size and digest(candidate) == expected_sha:
            return candidate
    raise PublicationError("Local asset content differs")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "Duplicate JSON key")
        result[key] = value
    return result


@dataclass(frozen=True)
class Asset:
    name: str
    size: int
    sha256: str
    content_type: str
    chunks: tuple = ()
    local: bytes | None = None


@dataclass(frozen=True)
class Plan:
    assets: tuple[Asset, ...]
    body: str


def load_plan(root):
    raw = (root / "docs/releases/v2.3.0-assets.json").read_bytes()
    manifest = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_object)
    require(set(manifest) == {"schemaVersion", "repository", "tag", "sourceCommit", "assets"}, "Unexpected manifest fields")
    require(type(manifest["schemaVersion"]) is int and manifest["schemaVersion"] == 1 and manifest["repository"] == REPOSITORY
            and manifest["tag"] == TAG and manifest["sourceCommit"] == SOURCE, "Manifest identity differs")
    require(isinstance(manifest["assets"], list) and len(manifest["assets"]) == 3, "Exactly three assets are required")
    assets, names = [], set()
    for entry in manifest["assets"]:
        name = entry.get("name")
        require(name in SPECS and name not in names, "Unexpected or duplicate asset name")
        names.add(name)
        size, sha, media, local_path = SPECS[name]
        require(type(entry.get("bytes")) is int and entry["bytes"] == size and entry.get("sha256") == sha, "Asset pin differs")
        allowed_media = {media, media + "; charset=utf-8"}
        if name == "ReleaseNotes-v2.3.0.md":
            allowed_media.update({"text/plain", "text/plain; charset=utf-8"})
        require(entry.get("contentType") in allowed_media, "Asset media type differs")
        common = {"name", "contentType", "bytes", "sha256"}
        if local_path:
            require(set(entry) == common | {"localPath"} and entry["localPath"] == local_path, "Local asset path differs")
            content = pinned_text((root / local_path).read_bytes(), size, sha)
            assets.append(Asset(name, size, sha, entry["contentType"], local=content))
        else:
            require(set(entry) == common | {"chunks"}, "ZIP asset fields differ")
            chunks = entry["chunks"]
            require(isinstance(chunks, list) and 1 <= len(chunks) <= 64, "Invalid ZIP chunk list")
            for chunk in chunks:
                require(set(chunk) == {"gitBlobSha1", "bytes", "sha256"}, "Unexpected chunk fields")
                require(isinstance(chunk["gitBlobSha1"], str) and re.fullmatch("[0-9a-f]{40}", chunk["gitBlobSha1"]), "Invalid Git blob SHA")
                require(isinstance(chunk["sha256"], str) and re.fullmatch("[0-9a-f]{64}", chunk["sha256"]), "Invalid chunk SHA256")
                require(type(chunk["bytes"]) is int and 0 < chunk["bytes"] <= 4 * 1024 * 1024, "Invalid chunk length")
            require(sum(chunk["bytes"] for chunk in chunks) == size, "Chunk lengths do not cover ZIP")
            assets.append(Asset(name, size, sha, entry["contentType"], tuple(chunks)))
    require(names == set(SPECS), "Asset set differs")
    notes = next(asset.local for asset in assets if asset.name == "ReleaseNotes-v2.3.0.md")
    marker = f"<!-- yingjing-yanwu-publisher:{TAG};source={SOURCE};manifest-sha256={digest(raw)} -->"
    return Plan(tuple(assets), marker + "\n\n" + notes.decode("utf-8").replace("\r\n", "\n"))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, file, code, message, headers, url):
        return None  # Never forward a bearer token to an unreviewed redirect.


class GitHub:
    def __init__(self, token):
        require(bool(token), "GITHUB_TOKEN is missing")
        self.token = token
        self.opener = urllib.request.build_opener(NoRedirect)

    def request(self, method, path, body=None, raw=None, media=None, allow_missing=False):
        if path.startswith("https://"):
            parts = urllib.parse.urlsplit(path)
            require(parts.scheme == "https" and parts.netloc == "uploads.github.com"
                    and re.fullmatch(re.escape(PREFIX) + r"/releases/[1-9][0-9]*/assets", parts.path)
                    and not parts.fragment, "Upload endpoint differs")
            query = urllib.parse.parse_qs(parts.query, strict_parsing=True)
            require(set(query) == {"name"} and len(query["name"]) == 1 and query["name"][0] in {staging(n) for n in SPECS}, "Upload name differs")
            url = path
        else:
            require(path.startswith(PREFIX + "/") and "\r" not in path and "\n" not in path, "API path differs")
            url = "https://api.github.com" + path
        headers = {"Authorization": "Bearer " + self.token, "Accept": "application/vnd.github+json",
                   "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "yingjing-yanwu-release-v2.3.0"}
        data = None
        if body is not None:
            data = json.dumps(body, ensure_ascii=False).encode("utf-8")
            headers["Content-Type"] = "application/json"
        if raw is not None:
            data = raw
            headers["Content-Type"] = media
        if data is not None:
            headers["Content-Length"] = str(len(data))
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        attempts = 3 if method == "GET" else 1
        for attempt in range(attempts):
            try:
                with self.opener.open(request, timeout=90) as response:
                    result = response.read(8 * 1024 * 1024 + 1)
                require(len(result) <= 8 * 1024 * 1024, "API response exceeds bound")
                if response.status == 204: return None
                return json.loads(result.decode("utf-8"), object_pairs_hook=unique_object)
            except urllib.error.HTTPError as error:
                if error.code == 404 and allow_missing:
                    return None
                if method == "GET" and error.code in (429, 500, 502, 503, 504) and attempt + 1 < attempts:
                    try:
                        wait = max(1, int(error.headers.get("Retry-After", str(2 ** attempt))))
                    except ValueError:
                        wait = 2 ** attempt
                    require(wait <= 30, "API rate limit requires a later rerun")
                    time.sleep(wait)
                    continue
                # No upload retry, replacement or deletion after an uncertain response.
                raise PublicationError(f"GitHub {method} returned HTTP {error.code}; no automatic deletion/replacement; rerun verifies server state") from None


def positive_id(value):
    require(type(value) is int and value > 0, "Invalid API object ID")
    return value


def main_pin(api):
    result = api.request("GET", PREFIX + "/git/ref/heads/main")
    require(result["object"]["type"] == "commit" and result["object"]["sha"] == SOURCE, "main moved; publication refused")


def materialize(api, asset):
    if asset.local is not None:
        raw = asset.local
    else:
        assembled = bytearray()
        for chunk in asset.chunks:
            result = api.request("GET", PREFIX + "/git/blobs/" + chunk["gitBlobSha1"])
            require(result.get("encoding") == "base64" and result.get("sha") == chunk["gitBlobSha1"]
                    and result.get("size") == chunk["bytes"] and isinstance(result.get("content"), str), "Blob metadata differs")
            try:
                data = base64.b64decode(result["content"].replace("\r", "").replace("\n", ""), validate=True)
            except ValueError:
                raise PublicationError("Invalid blob base64") from None
            require(len(data) == chunk["bytes"] and digest(data) == chunk["sha256"]
                    and git_blob_sha(data) == chunk["gitBlobSha1"], "Blob bytes/checksums differ")
            assembled.extend(data)
            require(len(assembled) <= asset.size, "Blob assembly exceeds asset length")
        raw = bytes(assembled)
    require(len(raw) == asset.size and digest(raw) == asset.sha256, "Complete asset length/SHA256 differs")
    return raw


def upload_url(release, name):
    url = release.get("upload_url", "").split("{", 1)[0]
    expected = f"https://uploads.github.com{PREFIX}/releases/{positive_id(release['id'])}/assets"
    require(url == expected, "Release upload URL differs")
    return url + "?" + urllib.parse.urlencode({"name": name})


RELEASE_ID = 478517869
BEFORE = '3ed921e40c398c2e732836e164883c5149ab80db'
BEFORE_BODY = 'e91792e99b165363747e7bce959a7e74d13ea845eb2711fb80a12920aadeff38'
PREVIOUS = {
    'ReleaseNotes-v2.3.0.md': (866287408, 2784, 'sha256:d02d41ceed715a6c8e6f2a636d4fb5021a80aba9f789aeb3b5986db74fea61b3'),
    'SHA256SUMS.txt': (866287461, 193, 'sha256:aed482ad3fd5c8fb31bc8e23a63227fb188f0d4aea59a33d9d875b7b12133984'),
    'yingjing-yanwu-v2.3.0-windows-x64.zip': (866287271, 38894578, 'sha256:8dd526d400512aafec8b3740dce9a467a0901dd4f6246491ef0aa6ee2b41b7ae'),
}
RELEASE_PATH = PREFIX + f"/releases/{RELEASE_ID}"


def staging(name):
    return "incoming-" + SOURCE[:10] + "-" + name


def backup(name):
    return "previous-" + BEFORE[:10] + "-" + name


def normalized(body):
    return body.replace("\r\n", "\n").strip()


def current_tag(api):
    target = api.request("GET", PREFIX + "/git/ref/tags/" + TAG)["object"]
    require(target["type"] == "commit" and target["sha"] in (BEFORE, SOURCE), "Unexpected tag target")
    return target["sha"]


def release_state(api, plan):
    page = api.request("GET", RELEASE_PATH)
    require(page["id"] == RELEASE_ID and page["tag_name"] == TAG and page["name"] == TITLE
            and not page["draft"] and not page["prerelease"] and not page.get("immutable")
            and page["target_commitish"] in (BEFORE, SOURCE), "Release identity or state changed")
    body = normalized(page["body"])
    require(body == normalized(plan.body) or digest(body.encode()) == BEFORE_BODY, "Release notes changed")
    return page


def verify_file(item, name, original):
    require(item.get("state") == "uploaded", "Not an uploaded asset")
    if original:
        require((item["id"], item["size"], item["digest"]) == PREVIOUS[name], "Previous asset differs")
    else:
        size, pin = SPECS[name][:2]
        require(item["size"] == size and item["digest"] == "sha256:" + pin, "New file checksum differs")
    positive_id(item["id"])


def inventory(api):
    rows = api.request("GET", RELEASE_PATH + "/assets?per_page=100")
    valid = {key: name for name in SPECS for key in (name, staging(name), backup(name))}
    found = {}
    for row in rows:
        key = row["name"]
        require(key in valid and key not in found, "Unknown or duplicate attachment")
        name = valid[key]
        old = row["id"] == PREVIOUS[name][0]
        require(key == name or key == (backup(name) if old else staging(name)), "Unexpected asset name")
        verify_file(row, name, old)
        found[key] = row
    for name in SPECS:
        require(name in found or (backup(name) in found and staging(name) in found), "Missing release data")
    return found


def rename(api, item, name, dest, old):
    verify_file(item, name, old)
    row = api.request("PATCH", PREFIX + "/releases/assets/" + str(item["id"]), body={"name": dest})
    require(row["id"] == item["id"] and row["name"] == dest, "Rename was not confirmed")
    verify_file(row, name, old)


def complete(api, plan):
    main_pin(api)
    require(current_tag(api) == SOURCE, "Updated tag is not visible")
    page = release_state(api, plan)
    require(normalized(page["body"]) == normalized(plan.body), "Updated notes differ")
    assets = inventory(api)
    for name in SPECS:
        require(name in assets and staging(name) not in assets, "Release switch is incomplete")
        verify_file(assets[name], name, False)
    return assets


def publish(api, plan):
    main_pin(api)
    current_tag(api)
    page = release_state(api, plan)
    items = inventory(api)
    # Upload and verify everything under distinct names before touching any live URL.
    for asset in plan.assets:
        name, stage = asset.name, staging(asset.name)
        if stage in items or (name in items and items[name]["id"] != PREVIOUS[name][0]):
            continue
        raw = materialize(api, asset)
        item = api.request("POST", upload_url(page, stage), raw=raw, media=asset.content_type)
        require(item["name"] == stage, "Unexpected upload name")
        for attempt in range(5):
            if item.get("digest"):
                break
            time.sleep(2)
            item = api.request("GET", PREFIX + "/releases/assets/" + str(positive_id(item["id"])))
        verify_file(item, name, False)
    main_pin(api)
    items = inventory(api)
    for name in SPECS:
        verify_file(items.get(staging(name)) or items[name], name, False)
    if current_tag(api) == BEFORE:
        # Both commits are verified against the backed-up lightweight tag.
        integration = "f054c310c4310a0b8bfa459f8b173e0ecc1b74c7"
        commit = api.request("GET", PREFIX + "/git/commits/" + SOURCE)
        require([p["sha"] for p in commit["parents"]] == [integration], "Unexpected verification commit")
        commit = api.request("GET", PREFIX + "/git/commits/" + integration)
        require([p["sha"] for p in commit["parents"]] == [BEFORE], "Unexpected source parent")
        updated = api.request("PATCH", PREFIX + "/git/refs/tags/" + TAG, body={"sha": SOURCE, "force": True})
        require(updated["object"]["sha"] == SOURCE, "Tag change was not confirmed")
    require(current_tag(api) == SOURCE, "Tag update failed")
    for name in SPECS:
        stage, previous = staging(name), backup(name)
        if stage not in items:
            continue
        if name in items:
            require(previous not in items, "Ambiguous previous asset")
            rename(api, items[name], name, previous, True)
        try:
            rename(api, items[stage], name, name, False)
        except Exception:
            # If a rename failed before reaching GitHub, restore the original link.
            fresh = inventory(api)
            if name not in fresh and previous in fresh and stage in fresh:
                rename(api, fresh[previous], name, name, True)
            raise
    page = release_state(api, plan)
    if normalized(page["body"]) != normalized(plan.body) or page["target_commitish"] != SOURCE:
        api.request("PATCH", RELEASE_PATH, body={"target_commitish": SOURCE, "body": plan.body})
    items = complete(api, plan)
    # Retire only the three exact originals already verified and archived offline.
    for name in SPECS:
        old = items.get(backup(name))
        if old is not None:
            verify_file(old, name, True)
            api.request("DELETE", PREFIX + "/releases/assets/" + str(old["id"]))
    require(set(complete(api, plan)) == set(SPECS), "Unexpected final attachments")
    return {"status": "updated-verified", "releaseId": RELEASE_ID, "source": SOURCE}


def main():
    require(len(sys.argv) == 1, "No command-line inputs are accepted")
    require(os.environ.get("GITHUB_REPOSITORY") == REPOSITORY
            and os.environ.get("GITHUB_EVENT_NAME") == "push"
            and os.environ.get("GITHUB_REF") == BRANCH, "Only the reviewed repository push branch is allowed")
    plan = load_plan(Path(__file__).resolve().parents[1])
    result = publish(GitHub(os.environ.get("GITHUB_TOKEN", "")), plan)
    result["url"] = f"https://github.com/{REPOSITORY}/releases/tag/{TAG}"
    print(json.dumps(result))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Publication stopped: {type(error).__name__}: {error}", file=sys.stderr)
        raise SystemExit(1)

"""Rebuild the 2.2.2 installer ZIP from the verified public package and source."""

import argparse
from hashlib import sha256
import json
from pathlib import Path, PurePosixPath
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


BASE_NAME = "yingjing-yanwu-v2.2.2-windows-x64.zip"
BASE_SHA = "dc39d6f6625d2d1a604acecba94e30e6f91c96b941a4132b8bee59a0d644cfd9"
SOURCE_COMMIT = "d9c2225b96881635e9a90bbd0c52c9c86150e59c"
SCRIPT_SHA = "af282f31b4c0a591bba30321c525cc83681b9fc039bf380e75bd892fdea7d405"
ROOT = "YingjingYanwu-2.2.2/"
ZIP_NAME = "yingjing-yanwu-v2.2.2-windows-x64-installer-r2.zip"
SUMS_NAME = "SHA256SUMS-v2.2.2-installer-r2.txt"
SCRIPT_NAME = "IntegratedMenu/PBZInstallRecovery.ps1"
MANIFEST_NAME = "PackageManifest.json"
NOTES = """## 2.2.2 安装包修订 R2

修复 Windows 8.3 短路径与长路径混用时，安装、升级或中断恢复可能提示 `RECOVERY_UNSAFE` 的问题。已正常安装 2.2.2 的玩家可以继续使用当前版本。

Installer R2 fixes a Windows path comparison that could stop installation, upgrades or interrupted-install recovery when short and long path names were mixed.

"""


def digest(data):
    return sha256(data).hexdigest()


def encode_json(data):
    return (json.dumps(data, indent=2, ensure_ascii=False) + "\n").encode()


def inventory(entries):
    return {name: {"bytes": len(raw), "sha256": digest(raw)} for name, raw in sorted(entries.items())}


def read_package(path):
    with ZipFile(path) as archive:
        entries = {}
        for member in archive.infolist():
            name = member.filename.removeprefix(ROOT)
            if (not member.filename.startswith(ROOT) or not name or member.is_dir() or "\\" in name
                    or name.startswith("/") or ".." in PurePosixPath(name).parts or name in entries):
                raise ValueError(f"Unexpected ZIP member: {member.filename}")
            entries[name] = archive.read(member)
    manifest = json.loads(entries.pop(MANIFEST_NAME))
    sums = entries.pop("SHA256SUMS.txt")
    if manifest["files"] != inventory(entries) or sums != checksum_text(manifest["files"]):
        raise ValueError("ZIP inventory differs")
    return manifest, entries


def checksum_text(items):
    return "".join(f"{info['sha256']}  {name}\n" for name, info in sorted(items.items())).encode()


def build(base, script, output):
    if digest(base.read_bytes()) != BASE_SHA:
        raise ValueError("The published 2.2.2 ZIP differs")
    script = script.read_bytes().replace(b"\r\n", b"\n")
    if digest(script) != SCRIPT_SHA:
        raise ValueError("The recovery script differs from the reviewed source commit")
    manifest, entries = read_package(base)
    if manifest["version"] != "2.2.2" or manifest["channel"] != "release" or manifest["installerRevision"] != "P4":
        raise ValueError("Unexpected base installation package")

    entries[SCRIPT_NAME] = script
    entries["更新说明.md"] = NOTES.encode() + entries["更新说明.md"]
    provenance = json.loads(entries["BuildProvenance.json"])
    provenance["installerUpdate"] = {"revision": "P4-R2", "sourceCommit": SOURCE_COMMIT,
                                     "baseArchiveSha256": BASE_SHA, "recoveryScriptSha256": SCRIPT_SHA}
    entries["BuildProvenance.json"] = encode_json(provenance)
    manifest["installerRevision"] = "P4-R2"
    manifest["files"] = inventory(entries)

    output.mkdir(parents=True, exist_ok=True)
    final_zip = output / ZIP_NAME
    temporary = final_zip.with_suffix(".tmp")
    files = {**entries, MANIFEST_NAME: encode_json(manifest), "SHA256SUMS.txt": checksum_text(manifest["files"])}
    with ZipFile(temporary, "w", ZIP_DEFLATED, compresslevel=7) as archive:
        for name, raw in sorted(files.items()):
            member = ZipInfo(ROOT + name, date_time=(2026, 12, 5, 0, 0, 0))
            member.create_system = 0
            archive.writestr(member, raw, ZIP_DEFLATED, compresslevel=7)
    if read_package(temporary) != (manifest, entries):
        raise ValueError("Assembled ZIP differs from the reviewed inventory")
    temporary.replace(final_zip)
    checksum = digest(final_zip.read_bytes())
    (output / SUMS_NAME).write_bytes(f"{checksum}  {ZIP_NAME}\n".encode())
    print(f"Verified {len(files)} files. {ZIP_NAME} SHA256 {checksum}", flush=True)
    return final_zip


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("script", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    build(args.base, args.script, args.output)

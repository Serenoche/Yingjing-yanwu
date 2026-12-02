"""Create a Steam compatibility installer from a verified 2.1.0 release."""

import argparse
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from assemble_checkpoint_210 import BARRIER, PRESSURE, copy_verified, file_hashes, local_file, read_json, write_json
from build import ROOT, sha256
from build_checkpoint_native import PROBE
from stage_checkpoint_210 import PRESETS, RUNTIME_DIR, SCRIPTS_DIR, installer_check


REVISION = "P2-SteamCompat-R1"
README = """# 影境演武 2.1.0 Steam 通用兼容补丁 R1

适用于 Steam 上进入影境演武时出现 `native-runtime-incompatible:PEImage`、或游戏 EXE 指纹与参考版不同的情况。Steam 非参考指纹会改为核对 52 图的地图索引、存档接口和存点解析器。通过检查后使用 2.1.0 的原版存点流程。

1. 退出游戏，完整解压到游戏目录外。
2. 双击「影境演武安装器.exe」，选中实际启动的游戏和原存档账号，然后点击「检查安装」。
3. 按提示安装或覆盖旧版，启动游戏后从标题页进入影境演武。
4. 如仍拒绝进入，退出游戏并点击「导出诊断」，把生成的 ZIP 连同报错发给作者。

安装时会备份原存档，使用同一套 52 图场地。卸载可使用本安装器的「卸载（保留进度）」。
"""


def assemble(base: Path, native: Path, output: Path) -> dict:
    if output.exists():
        raise FileExistsError(output)
    base_manifest_path = base / "PackageManifest.json"
    base_manifest = read_json(base_manifest_path)
    if base_manifest["version"] != "2.1.0" or base_manifest["channel"] != "release":
        raise ValueError("Expected an unpacked 2.1.0 release")

    checkpoint_root = Path(RUNTIME_DIR) / "CheckpointPayload"
    checkpoint_manifest = Path(RUNTIME_DIR) / "CheckpointPayloadHashes.json"
    barrier = (SCRIPTS_DIR / BARRIER).as_posix()
    pressure = (SCRIPTS_DIR / PRESSURE).as_posix()
    presets = (SCRIPTS_DIR / PRESETS).as_posix()
    checkpoint = read_json(base / checkpoint_manifest)
    admission = checkpoint["nativeCheckpointAdmission"]
    compiled = read_json(native / "DirectCheckpointBuild.json")
    if (checkpoint["slotCount"] != 60 or checkpoint["playableSlotCount"] != 52
            or checkpoint["reservedSlotCount"] != 8 or checkpoint["playerProfileCount"] != 8
            or checkpoint["referenceParser"] != compiled["referenceParser"]
            or admission["legacySteamParser"] != compiled["legacySteamParser"]
            or checkpoint["files"][presets] != compiled["presetSha256"]):
        raise ValueError("Native build and 2.1.0 checkpoint profiles do not match")

    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent, prefix="steam-compat-") as temporary:
        package = Path(temporary) / "package"
        for name, entry in base_manifest["files"].items():
            copy_verified(local_file(base, name), local_file(package, name), entry["sha256"])
        if file_hashes(package / checkpoint_root) != checkpoint["files"]:
            raise ValueError("Base checkpoint payload differs from its runtime manifest")

        checkpoint["files"][barrier] = compiled["dllSha256"]
        if "pressureSha256" in compiled:
            copy_verified(native / PRESSURE, package / checkpoint_root / pressure, compiled["pressureSha256"])
            checkpoint["files"][pressure] = compiled["pressureSha256"]
        admission["steamCompatibilityProbeSha256"] = compiled["steamCompatibilityProbeSha256"]
        copy_verified(native / BARRIER, package / checkpoint_root / barrier, compiled["dllSha256"])
        copy_verified(native / PROBE, package / "IntegratedMenu" / PROBE, admission["steamCompatibilityProbeSha256"])
        write_json(package / checkpoint_manifest, checkpoint)

        menu = package / "IntegratedMenu"
        for name in ("Install-PbzIntegratedMenu.ps1", "ArenaMaps.ps1", "AsciiJunction.ps1"):
            (menu / name).write_text((ROOT / "src/installer" / name).read_text(encoding="utf-8-sig"),
                                     encoding="utf-8-sig")
        (menu / "CheckpointPayload.ps1").write_bytes(installer_check(include_ascii_junction=False))
        (package / "README.md").write_text(README, encoding="utf-8")
        (package / "安装说明.txt").write_text(README, encoding="utf-8-sig")
        provenance = read_json(package / "BuildProvenance.json")
        write_json(package / "BuildProvenance.json", {
            **provenance, "channel": "internal", "installerRevision": REVISION, "nativeBuild": compiled,
            "compatibilityBaseManifestSha256": sha256(base_manifest_path),
        })

        inventory = {name: {"bytes": (package / name).stat().st_size, "sha256": digest}
                     for name, digest in file_hashes(package).items()}
        write_json(package / "PackageManifest.json", {
            **base_manifest, "name": "影境演武 2.1.0 Steam 通用兼容补丁 R1", "channel": "internal",
            "installerRevision": REVISION, "files": inventory,
        })
        sums = "".join(f"{entry['sha256']}  {name}\n" for name, entry in inventory.items())
        (package / "SHA256SUMS.txt").write_text(sums, encoding="utf-8")
        package.rename(output)
    return {"version": "2.1.0", "installerRevision": REVISION, "files": len(inventory), "output": str(output)}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("base", "native", "output"):
        parser.add_argument(f"--{option}", type=lambda value: Path(value).resolve(), required=True)
    try:
        print(json.dumps(assemble(**vars(parser.parse_args())), ensure_ascii=True, indent=2))
        return 0
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Checkpoint compatibility assembly stopped: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

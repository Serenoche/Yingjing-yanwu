"""Assemble the native-checkpoint installer from the release profile and verified local inputs."""

from __future__ import annotations

import argparse
from hashlib import sha256 as hash_bytes
from io import BytesIO
import json
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from arena_core import core_resources
from build import INSTALLER_PROBE_DLL, INSTALLER_PROBE_HASH, ROOT, sha256, verify_installer_probe
from build_checkpoint_native import PROBE
from stage_checkpoint_210 import CHECKPOINT_ARTWORK, MINGZHU_AI_INPUTS, PRESETS, RUNTIME_DIR, SCRIPTS_DIR
from stage_checkpoint_210 import includes_dream_blueprints


HOST = "影境演武安装器.exe"
INSTALLER_REVISION = "P4-R2"
BARRIER = "PBZSaveBarrier.dll"
PRESSURE = "PBZDreamPressureNative.dll"
UE4SS_400_ARCHIVE = "UE4SS_v4.0.0.zip"
UE4SS_400_SHA256 = "251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45"
UE4SS_400_FILES = (
    "dwmapi.dll", "ue4ss/UE4SS.dll", "ue4ss/LICENSE", "ue4ss/UE4SS-settings.ini",
    "ue4ss/Mods/shared/UEHelpers/UEHelpers.lua",
)
PBZ_LOADER_CONFIG = (
    "ue4ss/MemberVariableLayout.ini", "ue4ss/UE4SS_Signatures/GNatives.lua",
    "ue4ss/UE4SS_Signatures/GUObjectArray.lua",
    "ue4ss/Mods/mods.txt", "ue4ss/Mods/PBZTestArena/enabled.txt",
)
README = """# 影境演武 {version} 安装说明

演武使用 52 处原版存点。Steam 支持 1.0304629（CL-304629_JKS-17496）、参考版 CL-302256_JKS-17280 和旧版 CL-301524_JKS-17219。Epic 保留已适配的参考版本，其他 Epic 构建须通过原生存档接口和地图索引校验。

自订 AI 压力适用于 Steam CL-302256 和 CL-304629。Epic 使用原版 AI 压力。

Steam 游戏通过英文目录联接启动时，即使实际目录含非 ASCII 字符，也可以选择该英文联接安装。此流程使用随包的 UE4SS。

1. 完整解压到游戏目录外，退出游戏，等待平台同步。
2. 打开「影境演武安装器.exe」，选择对应的游戏位置和存档账号，点击「检查安装」。
3. 按检查结果安装或覆盖，再通过游戏平台正常启动，从标题页进入「影境演武」。
4. 遇到异常时在安装器里选择「导出诊断」。卸载时使用同一安装器的「卸载（保留进度）」。

Epic 的安装流程已在离线环境验证。实际更新后的 Epic 客户端尚待进场验证。
"""


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def write_json(path: Path, data) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def copy_verified(source: Path, destination: Path, digest: str) -> None:
    if not source.is_file() or sha256(source) != digest:
        raise ValueError(f"Input file does not match its manifest: {source.name}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)


def local_file(root: Path, name: str) -> Path:
    path = (root / name).resolve()
    if Path(name).is_absolute() or ".." in Path(name).parts or not path.is_relative_to(root.resolve()):
        raise ValueError(f"Invalid manifest path: {name}")
    return path


def file_hashes(root: Path) -> dict[str, str]:
    return {path.relative_to(root).as_posix(): sha256(path)
            for path in sorted(root.rglob("*")) if path.is_file()}


def add_containers(source: Path, runtime: Path, config: str, field: str, stems: tuple[str, ...]) -> None:
    assets = read_json(ROOT / "config" / config)
    expected = {f"{stem}.{ext}" for stem in stems for ext in ("ucas", "utoc", "pak")}
    if set(assets) != expected:
        raise ValueError(f"Incomplete asset manifest {config}")
    for name, digest in assets.items():
        copy_verified(source / name, runtime / "ArenaMaps" / name, digest)
    path = runtime / "ArenaMaps.json"
    manifest = read_json(path)
    manifest[field] = assets
    write_json(path, manifest)


def add_mingzhu_assets(source: Path, runtime: Path) -> None:
    add_containers(source, runtime, "MingzhuAssets.json", "mingzhuAssets",
                   ("PBZMingzhuGuardR6", "PBZMingzhuHealR9", "PBZMingzhuHealGrantR9", "PBZMingzhuJingYeR12"))

def add_consolidated_core(runtime):
    core,hud,legacy=core_resources(ROOT)
    for family, resources in (("ArenaCore",core),("ArenaComponents",hud)):
        for name,digest in resources.items():
            copy_verified(ROOT/"local-inputs"/family/name,runtime/"ArenaMaps"/name,digest)
    path=runtime/"ArenaMaps.json"
    manifest=read_json(path)
    manifest["arenaComponents"]={**core,**hud}
    manifest["legacyCoreInputs"]=legacy
    write_json(path,manifest)


def add_arena_components(source: Path, runtime: Path) -> None:
    add_containers(source, runtime, "ArenaComponents.json", "arenaComponents",
                   ("PBZArenaLimitsR1", "PBZArenaNoMedicineR1", "PBZArenaNoHitR2", "PBZArenaRegenR3",
                    "PBZArenaStatusR3", "PBZArenaStatusSpecialR3", "PBZArenaDodgeR3", "PBZArenaCostR3",
                    "PBZArenaStatusHudR4", "PBZArenaHudDataR4", "PBZArenaPalaceRegenR7"))


def use_native_status_hud(runtime: Path) -> None:
    path = runtime / "LoaderBridges/Hashes.json"
    manifest = read_json(path)
    if manifest.get("schemaVersion") != 1 or set(manifest["files"]) != {"PBZModFeaturesR1", "PBZFrostEventR3"}:
        raise ValueError("Unexpected base loader bridge manifest")
    write_json(path, {"schemaVersion": 2, "files": {"PBZModFeaturesR1": manifest["files"]["PBZModFeaturesR1"]}})


def stage_hashes(stage: Path, manifest: dict) -> dict[str, str]:
    checkpoint = manifest["flows"]["checkpoint"]
    expected = {name: entry["sha256"] for name, entry in checkpoint.items()}
    expected.update({f"UiAssets/{name}": digest for name, digest in manifest["menuBackgrounds"].items()})
    expected.update(manifest["menuTitles"])
    actual = file_hashes(stage)
    if actual.keys() != expected.keys() | {PRESETS}:
        raise ValueError("Staged checkpoint files or menu artwork are incomplete")
    if any(actual[name] != digest for name, digest in expected.items()):
        raise ValueError("Staged checkpoint files differ from the runtime manifest")
    return actual


def copy_reference_checkpoint(source: Path, overlay: Path, files: dict[str, str]) -> None:
    script_prefix = SCRIPTS_DIR.as_posix() + "/"
    missing_artwork = sorted(name for name in CHECKPOINT_ARTWORK if script_prefix + name not in files)
    if missing_artwork:
        raise ValueError("Reference checkpoint artwork missing from manifest: " + ", ".join(missing_artwork))

    inherited_files = {*CHECKPOINT_ARTWORK, "PBZPathIdentity.dll"}
    for name, digest in files.items():
        if not name.startswith(script_prefix):
            raise ValueError(f"Invalid reference checkpoint file path: {name}")
        relative = name[len(script_prefix):]
        if relative.startswith("UiAssets/") or relative in inherited_files:
            copy_verified(local_file(source, name), overlay / relative, digest)


def stage_loader(source: Path, destination: Path, hashes: dict[str, str], version: str,
                 archive: Path | None) -> dict:
    if version == "3.0.1" and archive is None:
        prefix = SCRIPTS_DIR.as_posix() + "/"
        for name, digest in hashes.items():
            if not name.startswith(prefix):
                copy_verified(local_file(source, name), destination / name, digest)
        return {"version": version, "commit": "1ceefac8"}
    if version != "4.0.0":
        raise ValueError(f"Unexpected UE4SS version or archive for this build: {version}")

    archive = archive or ROOT / "local-inputs" / UE4SS_400_ARCHIVE
    if not archive.is_file():
        raise FileNotFoundError(f"Provide the official UE4SS 4.0.0 archive at {archive} or use --ue4ss-zip")
    data = archive.read_bytes()
    if hash_bytes(data).hexdigest() != UE4SS_400_SHA256:
        raise ValueError("UE4SS archive must be the official UE4SS_v4.0.0.zip (30afe5ff)")
    with ZipFile(BytesIO(data)) as upstream:
        for name in UE4SS_400_FILES:
            target = destination / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(upstream.read(name))
    # The PBZ configuration was merged upstream after the 4.0.0 archives were published.
    for name in PBZ_LOADER_CONFIG:
        copy_verified(local_file(source, name), destination / name, hashes[name])
    return {"version": version, "commit": "30afe5ff", "archiveSha256": UE4SS_400_SHA256}


def assemble(base: Path, stage: Path, native: Path, installer: Path, output: Path, channel: str,
             ue4ss_zip: Path | None = None) -> dict:
    if output.exists():
        raise FileExistsError(output)

    profile = read_json(ROOT / "RELEASE_PROFILE.json")
    version = profile["version"]
    with_blueprints = includes_dream_blueprints(version)
    loader_version = profile["ue4ss"]["release" if channel == "release" else "development"]
    runtime_manifest = local_file(ROOT, profile["runtimeManifest"])
    base_runtime = base / RUNTIME_DIR
    distribution = read_json(base / "PackageManifest.json")
    reference = read_json(base_runtime / "CheckpointPayloadHashes.json")
    loader_hashes = read_json(base_runtime / "PayloadHashes.json")
    compiled = read_json(native / "DirectCheckpointBuild.json")
    host_build = read_json(installer / "InstallerBuild.json")
    probe_files = {name: (installer / name).read_bytes() for name in (INSTALLER_PROBE_DLL, INSTALLER_PROBE_HASH)}
    verify_installer_probe(probe_files[INSTALLER_PROBE_DLL], probe_files[INSTALLER_PROBE_HASH], host_build)
    scripts = stage / "Scripts"
    staged = stage_hashes(scripts, read_json(runtime_manifest))
    presets = read_json(scripts / PRESETS)
    if (distribution["version"] != profile["baseVersion"] or distribution["channel"] != "release"
            or compiled["referenceParser"] != reference["referenceParser"]
            or compiled["presetSha256"] != staged[PRESETS]
            or presets["slotCapacity"] != 60 or len(presets["maps"]) != 52
            or len(presets["players"]) != 8):
        raise ValueError("The native build, preset bundle and reference package do not match")
    if host_build["runtimeProfile"] != "checkpoint-210" or host_build["file"] != HOST:
        raise ValueError("An installer host built for checkpoint-210 is required")

    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent, prefix="native-210-") as temporary:
        package = Path(temporary) / "package"
        runtime = package / RUNTIME_DIR
        loader = stage_loader(base_runtime / "Payload", runtime / "Payload", loader_hashes, loader_version, ue4ss_zip)
        write_json(runtime / "PayloadHashes.json", file_hashes(runtime / "Payload"))

        checkpoint_root = runtime / "CheckpointPayload"
        overlay = checkpoint_root / SCRIPTS_DIR
        copy_reference_checkpoint(base_runtime / "CheckpointPayload", overlay, reference["files"])
        for name, digest in staged.items():
            copy_verified(local_file(scripts, name), overlay / name, digest)
        if with_blueprints:
            for source, (name, digest) in MINGZHU_AI_INPUTS.items():
                copy_verified(ROOT / "local-inputs/MingzhuAI" / source, overlay / name, digest)
        copy_verified(native / BARRIER, overlay / BARRIER, compiled["dllSha256"])
        copy_verified(native / PRESSURE, overlay / PRESSURE, compiled["pressureSha256"])
        write_json(runtime / "CheckpointPayloadHashes.json", {
            "schemaVersion": 2, "slotCount": 60, "playableSlotCount": 52, "reservedSlotCount": 8,
            "playerProfileCount": 8, "referenceParser": compiled["referenceParser"],
            "files": file_hashes(checkpoint_root),
            "nativeCheckpointAdmission": {
                "schemaVersion": 1, "nativeOnly": True, "legacySteamAllowed": True,
                "legacySteamParser": compiled["legacySteamParser"],
                "steamCompatibilityProbeSha256": compiled["steamCompatibilityProbeSha256"],
            },
        })

        # These base files contain common assets and read-only diagnostics.
        for name, entry in distribution["files"].items():
            if with_blueprints and name.startswith(f"{RUNTIME_DIR}/LoaderBridges/PBZFrostEventR3/"):
                continue
            if name.startswith(f"{RUNTIME_DIR}/LoaderBridges/") or name in {
                "Collect-PbzBetaDiagnostics.ps1", "导出问题日志.cmd", f"{RUNTIME_DIR}/ArenaMaps.json",
            }:
                copy_verified(local_file(base, name), package / name, entry["sha256"])
        if "MingzhuMoYuan.lua" in staged and "ArenaPakIntegrity.lua" not in staged:
            add_mingzhu_assets(ROOT / "local-inputs/MingzhuAssets", runtime)
        if with_blueprints:
            use_native_status_hud(runtime)
            if "ArenaPakIntegrity.lua" in staged:
                add_consolidated_core(runtime)
            else:
                add_arena_components(ROOT / "local-inputs/ArenaComponents", runtime)
        integrated = package / "IntegratedMenu"
        integrated.mkdir()
        for pattern in ("*.ps1", "*.cmd", "EpicNativeRequirements.json"):
            for path in (ROOT / "src/installer").glob(pattern):
                packaged = stage / path.name if path.name == "CheckpointPayload.ps1" else path
                shutil.copyfile(packaged, integrated / path.name)
        copy_verified(native / PROBE, integrated / PROBE, compiled["steamCompatibilityProbeSha256"])
        for name, data in probe_files.items():
            (integrated / name).write_bytes(data)
        copy_verified(installer / HOST, package / HOST, host_build["sha256"])
        shutil.copyfile(ROOT / "LICENSE", package / "LICENSE")
        shutil.copyfile(ROOT / "THIRD_PARTY_NOTICES.md", package / "THIRD_PARTY_NOTICES.md")
        shutil.copyfile(ROOT / "src/save_tool/vendor/LICENSE.MIT", package / "JSON-LICENSE.MIT")
        readme = README.format(version=version)
        readme += (f"\n安装包随附 UE4SS {loader_version}。"
                   "检查安装会显示现有 UE4SS 版本。可保留现有前置，或选择随包版本。"
                   "更换时会备份旧前置的被替换文件和配置，保留其他 MOD 与存档。\n")
        if with_blueprints:
            shutil.copyfile(ROOT / "tools/dream_blueprint.html", package / "造梦编辑器.html")
            shutil.copyfile(ROOT / f"docs/RELEASE_NOTES_{version}.md", package / "更新说明.md")
            readme += "\n双击「造梦编辑器.html」可离线编排挑战，再把种子带入游戏。版本改动见「更新说明.md」。\n"
        if "TheaterRuntime.lua" in staged:
            readme += ("\n本包包含「剧院」。已安装早期 2.3.0 的玩家可直接覆盖升级。"
                       "建议使用随包的 UE4SS 4.0.0 以支持鼠标调镜和 P 键推进。"
                       "安装后从游戏主菜单进入「影境演武 → 剧院」，按 F7 定格拍照。\n")
        (package / "README.md").write_text(readme, encoding="utf-8")
        (package / "安装说明.txt").write_text(readme, encoding="utf-8-sig")
        write_json(package / "BuildProvenance.json", {
            "schemaVersion": 1, "version": version, "channel": channel, "baseVersion": distribution["version"],
            "baseManifestSha256": sha256(base / "PackageManifest.json"),
            "runtimeManifestSha256": sha256(runtime_manifest),
            "ue4ss": loader,
            "nativeBuild": compiled, "installerBuild": host_build, "installed": False, "gameLaunched": False,
        })

        inventory = {name: {"bytes": (package / name).stat().st_size, "sha256": digest}
                     for name, digest in file_hashes(package).items()}
        write_json(package / "PackageManifest.json", {
            **distribution, "name": f"影境演武 {version}", "version": version, "channel": channel,
            "installerRevision": INSTALLER_REVISION,
            "supportedBuilds": {
                "steam": ["CL-304629_JKS-17496", "CL-302256_JKS-17280", "CL-301524_JKS-17219"],
                "epic": ["reference", "verified-native-profile-and-map-indices"],
            },
            "files": inventory,
        })
        sums = "".join(f"{entry['sha256']}  {name}\n" for name, entry in inventory.items())
        (package / "SHA256SUMS.txt").write_text(sums, encoding="utf-8")
        package.rename(output)
    return {"version": version, "channel": channel, "installerRevision": INSTALLER_REVISION,
            "ue4ss": loader, "mapSlots": 52, "files": len(inventory), "output": str(output)}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    for part in ("base", "stage", "native", "installer", "output"):
        parser.add_argument("--" + part, type=lambda value: Path(value).resolve(), required=True)
    parser.add_argument("--channel", choices=("internal", "release"), default="internal")
    parser.add_argument("--ue4ss-zip", type=Path, help=f"Path to the official {UE4SS_400_ARCHIVE}")
    try:
        print(json.dumps(assemble(**vars(parser.parse_args())), ensure_ascii=False, indent=2))
        return 0
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Checkpoint assembly stopped: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

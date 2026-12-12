"""Stage the native checkpoint runtime and presets for the selected release."""

from hashlib import sha256
import json
from pathlib import Path
import re
from tempfile import TemporaryDirectory

from data import (
    blood_forest_scenes, duanhun_scenes, jialongshan_scenes, lujia_village_scenes, meiguhu_scenes, pangzhen_scenes,
    ximeng_scenes, zhengdaodaying_scenes,
)
from data.xigu_checkpoints import STOCK_CAPACITY, add_maps, load_layout, runtime_lua


ROOT = Path(__file__).resolve().parents[1]
PROFILE = ROOT / "RELEASE_PROFILE.json"
PRESETS = "StockArenaPresets.json"
PLAYABLE_SLOTS = 52
RUNTIME_DIR = "NativeEnemyRuntime"
SCRIPTS_DIR = Path("ue4ss/Mods/PBZTestArena/Scripts")
ASCII_JUNCTION_MODULE = "PBZRuntimePath.lua"
CURRENT_CHECKPOINT_EXTRAS = ("HeiMoShangAwakening.lua", "LeiDangPhaseCannon.lua")
BLUEPRINT_MODULES = ("DreamBlueprintModel.lua", "DreamBlueprintStore.lua",
                     "DreamBlueprintCombat.lua", "DreamBlueprintUI.lua")
ARENA_COMPONENT_MODULES = ("ArenaComponents.lua", "ArenaLimits.lua", "ArenaLimitActions.lua",
                          "ArenaLimitConduct.lua", "ArenaLimitEffects.lua", "ArenaNoHit.lua",
                          "ArenaStatusSpecial.lua", "StatusBuildupHud.lua", "DreamPalaceRecovery.lua", "ArenaPakIntegrity.lua")
LOCALE_MODULES = ("ArenaLocale.lua", "ArenaLocaleEnglish.lua")
PRACTICE_MOVE_MODULES = ("PracticeMove.lua", "PracticeMoveData.lua", "PracticeMoveUI.lua")
THEATER_MODULES = tuple(f"Theater{name}.lua" for name in (
    "Advance", "Camera", "Combat", "Execution", "Mouse", "Photo", "PhotoInput", "Runtime", "Speed",
))
ATTACK_PERMISSION = "DreamPalaceAttackPermission.lua"
MINGZHU_MODULES = tuple(f"Mingzhu{name}.lua" for name in (
    "AggressionParameters", "AggressionPolicy", "AggressionWave", "BattleMusic", "CombatWave",
    "Config", "Encounters", "JingYe", "MieSlots", "MoYuan", "Rest", "RestState", "Roster",
))
MINGZHU_AI_INPUTS = {
    "catalog.lua": ("MingzhuMobCatalog.lua", "6b43a4f5b2d96e94e9bed8e9c81273d616eeb478f6a77eaf4b7c0789bfd36ffc"),
    "attack_runtime.lua": ("MingzhuAttackRuntime.lua", "a6abf8774b980b4cfbcf1580653a299ac4b71f10bba7ae0f2470eb74770135c3"),
    "attack_slots.lua": ("attack_slots.lua", "8df455273fdd8f5fd7f987814930a41c95d64a6451285b0380109cb0003db018"),
}
ITEM_MODULES = ("ArenaItems.lua", "ArenaItemActors.lua")
PALACE_MODULES = ("DreamPalacePlacement.lua",)
ARENA_MODULES = ("ArenaTerrain.lua", "ArenaBossMechanics.lua")
EQUIPMENT_MODULES = ("ArenaEquipmentMenu.lua", "WeaponEnhancement.lua", "WeaponSoul.lua")
TRAINING_DUMMY_MODULES = ("TrainingDummy.lua", "TrainingDummyDamage.lua", "TrainingDummyHud.lua")
XIGU_MODULES = ("PengMengScene.lua", "XiguBossArena.lua", "XiguBossRecovery.lua",
                "XiguBossScenes.lua", "XiguCheckpoint.lua", "XiguRoadFog.lua")
FOREST_MODULES = ("BloodForestScenes.lua", "ForestSnakeMarkers.lua", "PhantomRoadFog.lua")
LUJIACUN_MODULES = ("LuJiaCunScenes.lua",)
PANGZHEN_MODULES = ("PangzhenScenes.lua", "PangzhenWellFloor.lua")
MEIGUHU_MODULES = ("MeiGuHuScenes.lua",)
XIMENG_MODULES = ("XiMengScenes.lua",)
DUANHUN_MODULES = ("DuanhunScenes.lua",)
ZHENGDAODAYING_MODULES = ("ZhengDaoDaYingScenes.lua",)
JIALONGSHAN_MODULES = ("JialongshanScenes.lua",)
MENU_MODULES = ("ArenaGalleryData.lua", "ArenaMenuCatalog.lua", "ArenaMenuData.lua",
                "ArenaMusicPanel.lua", "ArenaSetupFlow.lua", "ArenaSetupMenu.lua")
PLAYER_MODULES = ("PlayerCustom.lua", "PlayerCustomSlider.lua", "PlayerCustomStats.lua")
MENU_BACKGROUNDS = tuple(f"arena-background-{page}.png" for page in ("music", "scene", "target", "character", "theater"))
# These titles ship alongside the inherited artwork but are absent from the base release.
MENU_TITLES = ("MenuTitleTheater.png",)
CHECKPOINT_ARTWORK = (
    "MenuTitleArena.png", "MenuTitleChallenge.png", "MenuTitleDream.png",
    "MenuTitleModFeatures.png", "MenuTitlePractice.png", "MenuTitleTest.png",
    "DreamPalaceEdgeMask.png", "DreamPalaceFailureTitle.png", "DreamPalaceResultFade.png",
    "BloodyPalaceRankJia.png", "BloodyPalaceRankYi.png", "BloodyPalaceRankBing.png",
    "BloodyPalaceRankDing.png", "BloodyPalaceRankWu.png",
    "BloodyPalaceEndingRedInk.png", "BloodyPalaceEndingTitle.png",
)


def read_sources(entries):
    scripts = {}
    for name, entry in entries.items():
        if not re.fullmatch(r"[A-Za-z0-9_]+\.lua", name):
            raise ValueError(f"Invalid Lua filename: {name}")
        path = (ROOT / entry["source"]).resolve()
        if not path.is_relative_to(ROOT / "src"):
            raise ValueError(f"Lua source outside src: {name}")
        content = path.read_bytes().replace(b"\r\n", b"\n")
        if sha256(content).hexdigest() != entry["sha256"]:
            raise ValueError(f"Lua source checksum mismatch: {name}")
        scripts[name] = content
    return scripts


def read_menu_artwork(entries, directory, kind, prefix=""):
    if directory is None:
        return {}
    artwork = {}
    for name, expected in entries.items():
        path = directory / name
        content = path.read_bytes()
        if sha256(content).hexdigest() != expected:
            raise ValueError(f"Menu {kind} checksum mismatch: {path}")
        artwork[prefix + name] = content
    return artwork


def write_files(directory, files):
    for name, content in files.items():
        destination = directory / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(content)


def installer_check(*, include_ascii_junction=True, extra_modules=()):
    template = (ROOT / "src/installer/CheckpointPayload.ps1").read_text(encoding="utf-8-sig")
    required = "'PBZSaveBarrier.dll','StockArenaPresets.json')"
    if template.count(required) != 1:
        raise ValueError("Checkpoint installer template changed")
    extra = ("StockBellArena.lua", "ShengQuXinChiScene.lua", "ShengQuXinChiArena.lua", "HuaShanSquad.lua", "GauntletTravel.lua",
             "TieYuCombo.lua", *extra_modules,
             *ITEM_MODULES, *PALACE_MODULES, *ARENA_MODULES, *EQUIPMENT_MODULES, *TRAINING_DUMMY_MODULES,
             *XIGU_MODULES, *FOREST_MODULES,
             *LUJIACUN_MODULES, *PANGZHEN_MODULES, *MEIGUHU_MODULES, *XIMENG_MODULES, *DUANHUN_MODULES,
             *ZHENGDAODAYING_MODULES, *JIALONGSHAN_MODULES,
             *MENU_MODULES, *PLAYER_MODULES, "InputActionHint.lua",
             *CHECKPOINT_ARTWORK, *MENU_TITLES, *(f"UiAssets/{name}" for name in MENU_BACKGROUNDS))
    if include_ascii_junction:
        extra = (ASCII_JUNCTION_MODULE, *extra)
    names = ",\n        ".join(repr(name) for name in extra)
    return template.replace(required, required[:-1] + ",\n        " + names + ")").encode("utf-8-sig")


def includes_dream_blueprints(version):
    series = re.fullmatch(r"2\.([123])\.[0-9]+", version)
    if not series:
        raise ValueError(f"Invalid checkpoint runtime source profile version: {version}")
    return series[1] != "1"


def checkpoint_extras(version):
    if not includes_dream_blueprints(version):
        return CURRENT_CHECKPOINT_EXTRAS
    modules = (CURRENT_CHECKPOINT_EXTRAS + BLUEPRINT_MODULES + MINGZHU_MODULES
               + (ATTACK_PERMISSION,) + ARENA_COMPONENT_MODULES + LOCALE_MODULES)
    if version.startswith("2.3."):
        modules += PRACTICE_MOVE_MODULES + THEATER_MODULES
    return modules


def load_runtime_sources():
    """Read the current release profile and verify every listed Lua source."""
    profile = json.loads(PROFILE.read_bytes())
    manifest = json.loads((ROOT / profile["runtimeManifest"]).read_bytes())
    checkpoint = manifest["flows"]["checkpoint"]
    background_hashes = manifest["menuBackgrounds"]
    native_scene_modules = (XIGU_MODULES + FOREST_MODULES + LUJIACUN_MODULES
                            + PANGZHEN_MODULES + MEIGUHU_MODULES + XIMENG_MODULES + DUANHUN_MODULES
                            + ZHENGDAODAYING_MODULES + JIALONGSHAN_MODULES)
    if (profile["schemaVersion"] != 2
            or manifest["schemaVersion"] != 1
            or manifest.keys() != {"schemaVersion", "flows", "menuBackgrounds", "menuTitles"}
            or manifest["menuTitles"].keys() != set(MENU_TITLES)
            or manifest["flows"].keys() != {"checkpoint"}
            or profile["runtimeModules"] != {"checkpoint": len(checkpoint)}
            or not {"HuaShanSquad.lua", "GauntletTravel.lua", "TieYuCombo.lua", ASCII_JUNCTION_MODULE,
                    *checkpoint_extras(profile["version"])} <= checkpoint.keys()
            or not set(native_scene_modules + MENU_MODULES + PLAYER_MODULES + ITEM_MODULES + PALACE_MODULES
                       + ARENA_MODULES + EQUIPMENT_MODULES + TRAINING_DUMMY_MODULES) <= checkpoint.keys()
            or background_hashes.keys() != set(MENU_BACKGROUNDS)):
        raise ValueError("Invalid checkpoint runtime source profile")

    return profile, manifest, read_sources(checkpoint)


def stage(base_presets, output, *, base_release=None, menu_backgrounds=None, menu_titles=None):
    profile, manifest, scripts = load_runtime_sources()

    if base_release is not None:
        base = json.loads((base_release / "PackageManifest.json").read_bytes())
        if base["version"] != profile["baseVersion"] or base["channel"] != "release":
            raise ValueError(f"Expected the {profile['baseVersion']} release directory")
        base_presets = base_release / RUNTIME_DIR / "CheckpointPayload" / SCRIPTS_DIR / PRESETS
        menu_backgrounds = menu_backgrounds or ROOT / "local-inputs/ArenaMenuBackgrounds"

    if menu_backgrounds is not None and menu_titles is None:
        menu_titles = menu_backgrounds.parent / "CheckpointMenuTitles"
    artwork = read_menu_artwork(manifest["menuBackgrounds"], menu_backgrounds, "background", "UiAssets/")
    titles = read_menu_artwork(manifest["menuTitles"], menu_titles, "title")

    layout = load_layout()
    if scripts["XiguCheckpoint.lua"] != runtime_lua(layout):
        raise ValueError("Regenerate XiguCheckpoint.lua from config/XiguCheckpointSlots.json")
    forest = blood_forest_scenes.load_layout()
    if scripts["BloodForestScenes.lua"] != blood_forest_scenes.runtime_lua(forest):
        raise ValueError("Regenerate BloodForestScenes.lua from config/BloodForestScenes.json")
    village = lujia_village_scenes.load_layout()
    if scripts["LuJiaCunScenes.lua"] != lujia_village_scenes.runtime_lua(village):
        raise ValueError("Regenerate LuJiaCunScenes.lua from config/LuJiaCunScenes.json")
    pangzhen = pangzhen_scenes.load_layout()
    if scripts["PangzhenScenes.lua"] != pangzhen_scenes.runtime_lua(pangzhen):
        raise ValueError("Regenerate PangzhenScenes.lua from config/PangzhenScenes.json")
    lake = meiguhu_scenes.load_layout()
    if scripts["MeiGuHuScenes.lua"] != meiguhu_scenes.runtime_lua(lake):
        raise ValueError("Regenerate MeiGuHuScenes.lua from config/MeiGuHuScenes.json")
    ximeng = ximeng_scenes.load_layout()
    if scripts["XiMengScenes.lua"] != ximeng_scenes.runtime_lua(ximeng):
        raise ValueError("Regenerate XiMengScenes.lua from config/XiMengScenes.json")
    duanhun = duanhun_scenes.load_layout()
    if scripts["DuanhunScenes.lua"] != duanhun_scenes.runtime_lua(duanhun):
        raise ValueError("Regenerate DuanhunScenes.lua from config/DuanhunScenes.json")
    zhengdaodaying = zhengdaodaying_scenes.load_layout()
    if scripts["ZhengDaoDaYingScenes.lua"] != zhengdaodaying_scenes.runtime_lua(zhengdaodaying):
        raise ValueError("Regenerate ZhengDaoDaYingScenes.lua from config/ZhengDaoDaYingScenes.json")
    jialongshan = jialongshan_scenes.load_layout()
    if scripts["JialongshanScenes.lua"] != jialongshan_scenes.runtime_lua(jialongshan):
        raise ValueError("Regenerate JialongshanScenes.lua from config/JialongshanScenes.json")
    try:
        bundle = add_maps(json.loads(base_presets.read_bytes()), layout)
        bundle = blood_forest_scenes.add_maps(bundle, forest)
        bundle = lujia_village_scenes.add_maps(bundle, village)
        bundle = pangzhen_scenes.add_maps(bundle, pangzhen)
        bundle = meiguhu_scenes.add_maps(bundle, lake)
        bundle = ximeng_scenes.add_maps(bundle, ximeng)
        bundle = duanhun_scenes.add_maps(bundle, duanhun)
        bundle = zhengdaodaying_scenes.add_maps(bundle, zhengdaodaying)
        bundle = jialongshan_scenes.add_maps(bundle, jialongshan)
    except (KeyError, TypeError) as error:
        raise ValueError("Invalid stock checkpoint template") from error
    playable = len(bundle["maps"])
    if playable != PLAYABLE_SLOTS:
        raise ValueError(f"Expected {PLAYABLE_SLOTS} native checkpoint presets, got {playable}")
    extras = checkpoint_extras(profile["version"])
    if includes_dream_blueprints(profile["version"]):
        extras += tuple(name for name, _ in MINGZHU_AI_INPUTS.values())
    installer = installer_check(extra_modules=extras)
    presets = (json.dumps(bundle, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
    if output.exists():
        raise FileExistsError(f"Checkpoint staging directory already exists: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent, prefix="checkpoint-210-") as directory:
        staged = Path(directory) / "Checkpoint"
        scripts_dir = staged / "Scripts"
        write_files(scripts_dir, {**scripts, **artwork, **titles})
        (scripts_dir / PRESETS).write_bytes(presets)
        (staged / "CheckpointPayload.ps1").write_bytes(installer)
        staged.rename(output)
    return {"total": STOCK_CAPACITY, "playable": playable, "reserved": STOCK_CAPACITY - playable,
            "playerProfiles": len(bundle["players"]), "luaModules": len(scripts),
            "menuBackgrounds": len(artwork), "menuTitles": len(titles),
            "presetSha256": sha256(presets).hexdigest()}

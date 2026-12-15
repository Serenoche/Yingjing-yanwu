"""Check the native checkpoint sources, presets and installer for the active release."""

from copy import deepcopy
from hashlib import sha256
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = "ue4ss/Mods/PBZTestArena/Scripts"
BOSS_FIXES = {"BloodyPalaceMechanics.lua", "Challenge.lua", "ChallengeMenu.lua", "ChiLianArena.lua",
              "LengTuArena.lua", "LionArena.lua", "SceneArena.lua", "main.lua"}
FOREST_MODULES = ("BloodForestScenes.lua", "ForestSnakeMarkers.lua", "PhantomRoadFog.lua")
sys.path.insert(0, str(ROOT / "tools"))
import assemble_checkpoint_210
import stage_checkpoint_210


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value), encoding="utf-8")


class Checkpoint210StageTests(unittest.TestCase):
    def test_ue4ss_400_loader_combines_verified_release_and_pbz_config(self):
        assembly = assemble_checkpoint_210
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            base, output, archive = root / "base", root / "payload", root / "loader.zip"
            hashes = {}
            for name in (*assembly.PBZ_LOADER_CONFIG, "ue4ss/Mods/mods.json", "ue4ss/UE4SS.dll"):
                source = base / name
                source.parent.mkdir(parents=True, exist_ok=True)
                data = f"base: {name}".encode()
                source.write_bytes(data)
                hashes[name] = sha256(data).hexdigest()
            with ZipFile(archive, "w") as upstream:
                for name in assembly.UE4SS_400_FILES:
                    upstream.writestr(name, f"upstream: {name}")
            with self.assertRaisesRegex(ValueError, "official UE4SS_v4.0.0.zip"):
                assembly.stage_loader(base, output, hashes, "4.0.0", archive)
            self.assertFalse(output.exists())
            with patch.object(assembly, "UE4SS_400_SHA256", sha256(archive.read_bytes()).hexdigest()):
                loader = assembly.stage_loader(base, output, hashes, "4.0.0", archive)
            self.assertEqual(loader["commit"], "30afe5ff")
            self.assertEqual(set(assembly.file_hashes(output)), set(assembly.UE4SS_400_FILES + assembly.PBZ_LOADER_CONFIG))
            self.assertEqual((output / "ue4ss/UE4SS.dll").read_bytes(), b"upstream: ue4ss/UE4SS.dll")
            legacy = root / "legacy"
            loader = assembly.stage_loader(base, legacy, hashes, "3.0.1", None)
            self.assertEqual(loader["commit"], "1ceefac8")
            self.assertEqual(assembly.file_hashes(legacy), hashes)

    def test_versioned_modules_are_required_by_the_matching_profile(self):
        profile = json.loads(stage_checkpoint_210.PROFILE.read_bytes())
        manifest = json.loads((ROOT / profile["runtimeManifest"]).read_bytes())
        modules = manifest["flows"]["checkpoint"]
        blueprints = stage_checkpoint_210.BLUEPRINT_MODULES
        moves = stage_checkpoint_210.PRACTICE_MOVE_MODULES
        theater = stage_checkpoint_210.THEATER_MODULES
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "profile.json"
            local_manifest = Path(tmp) / "manifest.json"
            profile["runtimeManifest"] = str(local_manifest)
            with patch.object(stage_checkpoint_210, "PROFILE", path):
                for version in ("2.2.2", "2.3.0", "2.3.1"):
                    profile["version"] = version
                    profile["runtimeModules"]["checkpoint"] = len(modules)
                    write_json(path, profile)
                    write_json(local_manifest, manifest)
                    _, _, verified = stage_checkpoint_210.load_runtime_sources()
                    self.assertEqual(verified.keys(), modules.keys())
                    has_practice_moves = version.startswith("2.3.")
                    required = blueprints + moves + theater if has_practice_moves else blueprints
                    self.assertEqual(set(moves).intersection(stage_checkpoint_210.checkpoint_extras(version)),
                                     set(moves) if has_practice_moves else set())
                    for name in required:
                        with self.subTest(version=version, missing=name):
                            entry = modules.pop(name)
                            profile["runtimeModules"]["checkpoint"] = len(modules)
                            write_json(path, profile)
                            write_json(local_manifest, manifest)
                            with self.assertRaisesRegex(ValueError, "Invalid checkpoint runtime source profile"):
                                stage_checkpoint_210.load_runtime_sources()
                            modules[name] = entry
                profile["version"] = "2.1.5"
                for name in blueprints + moves + theater:
                    del modules[name]
                profile["runtimeModules"]["checkpoint"] = len(modules)
                write_json(local_manifest, manifest)
                write_json(path, profile)
                _, _, previous = stage_checkpoint_210.load_runtime_sources()
            self.assertEqual(previous.keys(), modules.keys())
            installer = stage_checkpoint_210.installer_check(
                extra_modules=stage_checkpoint_210.checkpoint_extras("2.1.5")).decode("utf-8-sig")
            self.assertTrue(all(f"'{name}'" not in installer for name in blueprints + moves + theater))

    def test_reference_checkpoint_inherits_and_validates_artwork(self):
        with TemporaryDirectory() as tmp:
            source = Path(tmp) / "reference"
            overlay = Path(tmp) / "overlay"
            artwork = stage_checkpoint_210.CHECKPOINT_ARTWORK
            carried = (*artwork, "UiAssets/ink-background.png", "PBZPathIdentity.dll")
            manifest = {}
            for name in (*carried, "main.lua", "PBZDreamPressureNative.dll"):
                relative = f"{SCRIPTS}/{name}"
                content = name.encode("ascii")
                path = source / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)
                manifest[relative] = sha256(content).hexdigest()

            assemble_checkpoint_210.copy_reference_checkpoint(source, overlay, manifest)
            self.assertEqual(assemble_checkpoint_210.file_hashes(overlay), {
                name: manifest[f"{SCRIPTS}/{name}"] for name in carried
            })

            filename = "DreamPalaceResultFade.png"
            relative = f"{SCRIPTS}/{filename}"
            incomplete = dict(manifest)
            del incomplete[relative]
            rejected = Path(tmp) / "rejected"
            with self.assertRaisesRegex(ValueError, r"artwork missing from manifest: DreamPalaceResultFade\.png"):
                assemble_checkpoint_210.copy_reference_checkpoint(source, rejected, incomplete)
            self.assertFalse(rejected.exists())

            (source / relative).write_bytes(b"corrupt artwork")
            with self.assertRaisesRegex(ValueError, r"does not match its manifest: DreamPalaceResultFade\.png"):
                assemble_checkpoint_210.copy_reference_checkpoint(source, rejected, manifest)

    def test_release_stages_only_the_native_checkpoint_runtime(self):
        slots = {f"PBZArenaStockMap{number:02d}": {} for number in range(1, 6)}
        slots["PBZArenaStockMap03"] = {
            "BellSaveID": "",
            "PBZGameSystem": {"LastSaveActorID": "None", "CurrentLevelName": "PBZ_Xigu_WP"},
            "EventPipeline": dict.fromkeys(("ComponentInfoJson", "ComponentsOwnerActorInfo", "GlobalTags",
                                           "ExecuteNodeGuid", "SaveInfoJson", "FlowTags"), {}),
            "BellManager": dict.fromkeys(("ActivateBellIDs", "ActivateCraneBellIDs", "DisableTeleportBellIDs",
                                         "RecentlyInteractedBellIDByMap", "RecentlyInteractedAtByMap"), {}),
        }
        slots["PBZArenaStockMap04"] = deepcopy(slots["PBZArenaStockMap03"])
        presets = {"schemaVersion": 2, "slotCapacity": 60, "maps": slots, "players": [{}] * 8}
        with TemporaryDirectory() as tmp:
            base = Path(tmp) / "base"
            base_runtime = base / "NativeEnemyRuntime"
            output = Path(tmp) / "stage"
            write_json(base / "PackageManifest.json", {"version": "2.0.3", "channel": "release"})
            write_json(base_runtime / "CheckpointPayload" / SCRIPTS / "StockArenaPresets.json", presets)
            profile = json.loads(stage_checkpoint_210.PROFILE.read_bytes())
            runtime = json.loads((ROOT / profile["runtimeManifest"]).read_bytes())
            checkpoint = runtime["flows"]["checkpoint"]
            self.assertTrue(BOSS_FIXES <= checkpoint.keys())
            self.assertTrue({"BloodyPalace.lua", "BloodyPalaceProgress.lua", "ChallengeSignals.lua"} <= checkpoint.keys())
            backgrounds = Path(tmp) / "menu-backgrounds"
            backgrounds.mkdir()
            for name in stage_checkpoint_210.MENU_BACKGROUNDS:
                content = f"local menu background fixture for {name}".encode("ascii")
                (backgrounds / name).write_bytes(content)
                runtime["menuBackgrounds"][name] = sha256(content).hexdigest()
            titles = Path(tmp) / "CheckpointMenuTitles"
            titles.mkdir()
            title = titles / "MenuTitleTheater.png"
            title.write_bytes(b"local theater title fixture")
            runtime["menuTitles"][title.name] = sha256(title.read_bytes()).hexdigest()
            profile["runtimeManifest"] = str(Path(tmp) / "RuntimeManifest.json")
            write_json(Path(profile["runtimeManifest"]), runtime)
            profile_path = Path(tmp) / "ReleaseProfile.json"
            write_json(profile_path, profile)
            with patch.object(stage_checkpoint_210, "PROFILE", profile_path):
                first_background = backgrounds / stage_checkpoint_210.MENU_BACKGROUNDS[0]
                original = first_background.read_bytes()
                first_background.write_bytes(b"wrong image")
                with self.assertRaisesRegex(ValueError, "Menu background checksum mismatch"):
                    stage_checkpoint_210.stage(None, output, base_release=base, menu_backgrounds=backgrounds)
                self.assertFalse(output.exists())
                first_background.write_bytes(original)
                original_title = title.read_bytes()
                title.write_bytes(b"wrong title")
                with self.assertRaisesRegex(ValueError, "Menu title checksum mismatch"):
                    stage_checkpoint_210.stage(None, output, base_release=base, menu_backgrounds=backgrounds)
                self.assertFalse(output.exists())
                title.write_bytes(original_title)
                report = stage_checkpoint_210.stage(None, output, base_release=base, menu_backgrounds=backgrounds)
            self.assertEqual({path.name for path in output.iterdir()}, {"Scripts", "CheckpointPayload.ps1"})
            self.assertEqual(report["luaModules"], len(checkpoint))
            self.assertIn("arena-background-theater.png", stage_checkpoint_210.MENU_BACKGROUNDS)
            self.assertEqual(report["menuBackgrounds"], len(stage_checkpoint_210.MENU_BACKGROUNDS))
            self.assertEqual(report["menuTitles"], 1)
            self.assertNotIn(title.name, stage_checkpoint_210.CHECKPOINT_ARTWORK)
            self.assertEqual((output / "Scripts" / title.name).read_bytes(), title.read_bytes())
            staged = assemble_checkpoint_210.stage_hashes(output / "Scripts", runtime)
            self.assertEqual(staged[title.name], runtime["menuTitles"][title.name])
            self.assertEqual(report["playable"], 52)
            self.assertEqual(report["reserved"], 8)
            scripts = output / "Scripts"
            self.assertEqual({path.name for path in scripts.glob("*.lua")}, checkpoint.keys())
            self.assertFalse((scripts / "LionOverheat.lua").exists())
            for name, entry in checkpoint.items():
                with self.subTest(module=name):
                    self.assertEqual(sha256((scripts / name).read_bytes()).hexdigest(), entry["sha256"])
            self.assertTrue((output / "CheckpointPayload.ps1").is_file())
            script = (output / "CheckpointPayload.ps1").read_text(encoding="utf-8-sig")
            self.assertIn(f"'{title.name}'", script)
            self.assertIn("$data.playableSlotCount -ne 52 -or $data.reservedSlotCount -ne 8", script)
            self.assertIn("'PBZRuntimePath.lua'", script)
            for name in (stage_checkpoint_210.ATTACK_PERMISSION, "ArenaLocale.lua", "ArenaLocaleEnglish.lua",
                         *stage_checkpoint_210.MINGZHU_MODULES, *stage_checkpoint_210.PRACTICE_MOVE_MODULES,
                         *(asset for asset, _ in stage_checkpoint_210.MINGZHU_AI_INPUTS.values())):
                self.assertIn(f"'{name}'", script)
            legacy_installer = stage_checkpoint_210.installer_check(include_ascii_junction=False).decode("utf-8-sig")
            self.assertNotIn("'PBZRuntimePath.lua'", legacy_installer)
            for name in ("HeiMoShangAwakening.lua", "LeiDangPhaseCannon.lua",
                         "DreamBlueprintModel.lua", "DreamBlueprintStore.lua",
                         "DreamBlueprintCombat.lua", "DreamBlueprintUI.lua",
                         *(name for name, _ in stage_checkpoint_210.MINGZHU_AI_INPUTS.values())):
                self.assertIn(f"'{name}'", script)
                self.assertNotIn(f"'{name}'", legacy_installer)
            for name in (FOREST_MODULES + ("LuJiaCunScenes.lua",) + stage_checkpoint_210.PANGZHEN_MODULES
                         + stage_checkpoint_210.MEIGUHU_MODULES + stage_checkpoint_210.XIMENG_MODULES
                         + stage_checkpoint_210.DUANHUN_MODULES + stage_checkpoint_210.ZHENGDAODAYING_MODULES
                         + stage_checkpoint_210.JIALONGSHAN_MODULES
                         + stage_checkpoint_210.MENU_MODULES + stage_checkpoint_210.PLAYER_MODULES + stage_checkpoint_210.ITEM_MODULES
                         + stage_checkpoint_210.ARENA_MODULES + stage_checkpoint_210.EQUIPMENT_MODULES
                         + stage_checkpoint_210.TRAINING_DUMMY_MODULES):
                self.assertTrue((output / "Scripts" / name).is_file(), name)
                self.assertIn(f"'{name}'", script)
            built = json.loads((output / "Scripts/StockArenaPresets.json").read_bytes())
            self.assertEqual(list(built["maps"]), [f"PBZArenaStockMap{n:02d}" for n in range(1, 53)])
            self.assertEqual(built["players"], presets["players"])
            for slot, original in presets["maps"].items():
                self.assertEqual(built["maps"][slot], original)
            forest = json.loads((ROOT / "config/BloodForestScenes.json").read_bytes())
            village = json.loads((ROOT / "config/LuJiaCunScenes.json").read_bytes())
            pangzhen = json.loads((ROOT / "config/PangzhenScenes.json").read_bytes())
            meiguhu = json.loads((ROOT / "config/MeiGuHuScenes.json").read_bytes())
            duanhun = json.loads((ROOT / "config/DuanhunScenes.json").read_bytes())
            zhengdaodaying = json.loads((ROOT / "config/ZhengDaoDaYingScenes.json").read_bytes())
            jialongshan = json.loads((ROOT / "config/JialongshanScenes.json").read_bytes())
            for layout, first in ((forest, 12), (village, 17), (pangzhen, 23), (meiguhu, 32), (duanhun, 41),
                                  (zhengdaodaying, 43), (jialongshan, 47)):
                for n, scene in enumerate(layout["scenes"], first):
                    map_name = scene.get("map", layout.get("map"))
                    preset = built["maps"][f"PBZArenaStockMap{n:02d}"]
                    pose = {"Location": scene["anchor"], "Rotation": scene["rotation"]}
                    game = preset["PBZGameSystem"]
                    self.assertEqual(game["CurrentLevelName"], map_name)
                    self.assertEqual(game["PlayerTransform"], pose)
                    self.assertEqual(game["ReviveTransform"], pose)
                    self.assertEqual(preset["EventPipeline"]["LoadedDataLayer"], {map_name: scene["loadedLayers"]})
                    self.assertEqual(preset["EventPipeline"]["UnLoadedDataLayer"], {map_name: scene["unloadedLayers"]})
                    self.assertFalse(preset["BellSaveID"])
                    self.assertFalse(preset["BellManager"]["NeedUnLockBigMapMaskWidgetNames"])
            lijiu, menghua = duanhun["scenes"]
            self.assertEqual(lijiu["bellSaveId"], "Bell_DH_003")
            self.assertEqual(menghua["bellSaveId"], "Bell_DH_004")
            self.assertEqual(menghua["phaseReturnPoints"], [{"X": -194355, "Y": -106234, "Z": 62025.365}])
            self.assertEqual(menghua["anchor"], {"X": -193546.77, "Y": -102948.51, "Z": 61516.68})
            self.assertEqual(menghua["recommendedEncounters"], ["BP_Monster_MengHua"])
            self.assertEqual([scene["id"] for scene in zhengdaodaying["scenes"]], [
                "zhengdaodaying_wanjun", "zhengdaodaying_sangaota", "zhengdaodaying_wulengshuang", "zhengdaodaying_yubi",
            ])
            yubi = zhengdaodaying["scenes"][-1]
            self.assertEqual(yubi["phaseReturnPoints"][0], {"X": 31027, "Y": 55940, "Z": 5889})
            self.assertEqual(yubi["checkpointBell"]["id"], "Bell_YXZR_009")
            for n, scene in enumerate(zhengdaodaying["scenes"], 43):
                game = built["maps"][f"PBZArenaStockMap{n:02d}"]["PBZGameSystem"]
                self.assertEqual(game["ReviveCameraRotation"], scene["reviveCameraRotation"])
            _, _, yanyan, jade, huang_p1, huang_p2 = jialongshan["scenes"]
            self.assertEqual(len(yanyan["roadFogs"][-1]["points"]), 11)
            self.assertEqual(len(yanyan["phaseReturnPoints"]), 1)
            self.assertEqual(jade["bellSaveId"], huang_p1["bellSaveId"])
            self.assertFalse(jade["checkpointBell"].get("relocate"))
            self.assertTrue(huang_p1["checkpointBell"]["relocate"])
            self.assertTrue(huang_p1["blockedTraversal"]["BP_MagicDoor_C_UAID_E89C25A75120FEDA02_1547222481"])
            self.assertEqual(huang_p2["bellSaveId"], "JJYBP_Brokenbell_01")
            self.assertEqual(huang_p2["recommendedEncounters"], ["BP_Monster_MBossVariants"])
            self.assertEqual(built["maps"]["PBZArenaStockMap52"]["PBZGameSystem"]["LastSaveActorID"], "None")
            self.assertGreater(huang_p2["anchor"]["Z"] - huang_p1["anchor"]["Z"], 9_000_000)
            self.assertTrue(all(scene["guardTerrainDefeat"] for scene in pangzhen["scenes"]))
            ximeng = json.loads((ROOT / "config/XiMengScenes.json").read_bytes())
            for n, scene in enumerate(ximeng["scenes"], 39):
                preset = built["maps"][f"PBZArenaStockMap{n:02d}"]
                game = preset["PBZGameSystem"]
                pose = {"Location": scene["anchor"], "Rotation": scene["rotation"]}
                self.assertEqual(game["CurrentLevelName"], ximeng["map"])
                self.assertEqual(game["PlayerTransform"], pose)
                self.assertEqual(game["ReviveTransform"], pose)
                self.assertEqual(preset["EventPipeline"]["UnLoadedDataLayer"], {ximeng["map"]: scene["unloadedLayers"]})
                if scene.get("moveCheckpointBell"):
                    self.assertEqual(game["LastSaveActorID"], "None")
                    self.assertEqual(preset["BellSaveID"], "")
                    self.assertEqual(preset["BellManager"], built["maps"]["PBZArenaStockMap36"]["BellManager"])
                else:
                    self.assertEqual(game["LastSaveActorID"], "Bell_XM_012")
                    self.assertEqual(preset["BellSaveID"], "Bell_XM_012")
                    self.assertEqual(preset["BellManager"]["RecentlyInteractedBellIDByMap"], {"XiMeng": "Bell_XM_012"})
            summer, winter = (scene["loadedLayers"][0] for scene in forest["scenes"][-2:])
            self.assertTrue(summer.endswith(".A03_0_FuJiZhiLin_Summer"))
            self.assertTrue(winter.endswith(".A03_0_FuJiZhiLin_Winter"))
            for name in stage_checkpoint_210.MENU_BACKGROUNDS:
                self.assertEqual((output / "Scripts/UiAssets" / name).read_bytes(), (backgrounds / name).read_bytes())
                self.assertIn(f"'UiAssets/{name}'", script)
            for name in stage_checkpoint_210.CHECKPOINT_ARTWORK:
                self.assertIn(f"'{name}'", script)

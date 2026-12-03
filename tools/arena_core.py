"""Release inventory shared by the installer and the internal launcher."""
import json
from pathlib import Path


def read(path):
    return json.loads(path.read_bytes())


def core_resources(root=Path(__file__).resolve().parents[1]):
    arena = read(root / "config/ArenaComponents.json")
    hud = {k:v for k,v in arena.items() if Path(k).stem in ("PBZArenaHudDataR4", "PBZArenaStatusHudR4")}
    legacy = {k:v for k,v in arena.items() if k not in hud}
    legacy.update(read(root / "config/MingzhuAssets.json"))
    core = read(root / "config/ArenaCore.json")
    if set(core) != {"PBZArenaCore."+ext for ext in ("pak","utoc","ucas")} or len(hud)!=6 or len(legacy)!=39:
        raise ValueError("Incomplete 2.2.0 core inputs")
    return core, hud, legacy

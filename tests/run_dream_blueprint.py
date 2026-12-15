"""Run blueprint and shared Dream Palace checkpoint tests with Lua 5.4 or lupa.lua54.

    python tests/run_dream_blueprint.py
    python tests/run_dream_blueprint.py --scripts path/to/staged/Scripts
"""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


TESTS = Path(__file__).resolve().parent


def run_test(test, scripts, account, lua):
    if lua:
        env = dict(os.environ, PBZ_BLUEPRINT_TEST_SCRIPTS=scripts.as_posix())
        setup = 'assert(_VERSION == "Lua 5.4"); package.path = os.getenv("PBZ_BLUEPRINT_TEST_SCRIPTS") .. "/?.lua"'
        subprocess.run([lua, "-E", "-e", setup, str(test), str(account)], cwd=account, env=env, check=True)
    else:
        try:
            from lupa.lua54 import LuaRuntime
        except ImportError:
            raise SystemExit("Install Lua 5.4 or the Python package 'lupa' to run these tests.") from None
        runtime = LuaRuntime(unpack_returned_tuples=True)
        runtime.globals().package.path = (scripts / "?.lua").as_posix()
        runtime.eval("assert(loadfile(...))", test.as_posix())(account.as_posix())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scripts", type=Path, help="Use an already staged checkpoint Scripts directory")
    args = parser.parse_args()
    lua = shutil.which("lua5.4") or shutil.which("lua54") or shutil.which("lua")
    with TemporaryDirectory() as tmp:
        scratch = Path(tmp)
        if args.scripts:
            scripts = args.scripts.resolve(strict=True)
        else:
            sys.path.insert(0, str(TESTS.parent / "tools"))
            from stage_checkpoint_210 import load_runtime_sources, write_files
            _, _, modules = load_runtime_sources()
            scripts = scratch / "Scripts"
            write_files(scripts, modules)
        tests = sorted(TESTS.glob("test_dream_blueprint_*.lua"))
        tests.extend(TESTS / name for name in (
            "test_dream_palace_balance.lua", "test_dream_palace_rebirth.lua", "test_dream_palace_tier_rules.lua",
            "test_dream_palace_rewards.lua", "test_mingzhu_qishu.lua",
        ))
        for test in tests:
            account = scratch / test.stem
            account.mkdir()
            run_test(test, scripts, account, lua)


if __name__ == "__main__":
    main()

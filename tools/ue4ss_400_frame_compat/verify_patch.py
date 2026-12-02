"""Run the compiled guard, verify its PE metadata, and exercise the shipped updater."""

import argparse
import base64
import ctypes as c
from hashlib import sha256
import json
from pathlib import Path
import shutil
import struct
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import pefile

from build_patch import CALL_BYTES, DEFAULT_OUTPUT, ENTRY_BYTES, GAME_SHA, HOOK_ENTRY, ORIGINAL_CALL
from build_patch import PATCH_SITE, ZIP_NAME, jump


def configure(dll, name, result, *args):
    function = getattr(dll, name)
    function.restype = result
    function.argtypes = args
    return function


def verify_binary(stage, layout):
    loader = stage / "UE4SS.dll"
    pe = pefile.PE(str(loader), fast_load=True)
    assert pe.verify_checksum()
    assert pe.get_data(ORIGINAL_CALL, len(CALL_BYTES)) == CALL_BYTES
    guard_rva = layout["rva"]
    labels = layout["labels"]
    assert pe.get_data(PATCH_SITE, len(ENTRY_BYTES)) == jump(PATCH_SITE, guard_rva) + b"\x90\x90"
    for key, destination in (("JumpOriginal", ORIGINAL_CALL), ("JumpContinue", PATCH_SITE + len(ENTRY_BYTES))):
        rva = guard_rva + labels[key]
        assert pe.get_data(rva, 5) == jump(rva, destination)
    assert pe.get_data(guard_rva + labels["FrameGuardEnd"] - 12, 7) == ENTRY_BYTES

    kernel = c.WinDLL("kernel32", use_last_error=True)
    open_image = configure(kernel, "LoadLibraryExW", c.c_void_p, c.c_wchar_p, c.c_void_p, c.c_uint32)
    close_image = configure(kernel, "FreeLibrary", c.c_int, c.c_void_p)
    lookup = configure(c.WinDLL("ntdll"), "RtlLookupFunctionEntry", c.POINTER(c.c_uint32),
                       c.c_uint64, c.POINTER(c.c_uint64), c.c_void_p)
    # Map the PE as an image without starting UE4SS or resolving its imports.
    module = open_image(str(loader.resolve()), None, 1)
    if not module:
        raise c.WinError(c.get_last_error())
    try:
        image_base = c.c_uint64()
        guard_entry = lookup(module + guard_rva + 15, c.byref(image_base), None)
        assert guard_entry and image_base.value == module
        start, end, unwind = guard_entry[:3]
        assert start == guard_rva and end == guard_rva + labels["FrameGuardEnd"]
        parent_frame = pe.get_data(HOOK_ENTRY[2], 4)[3]
        assert c.string_at(module + unwind, 16) == bytes((0x21, 0, 0, parent_frame)) + struct.pack("<III", *HOOK_ENTRY)
        assert lookup(module + ORIGINAL_CALL, c.byref(image_base), None)[:3] == list(HOOK_ENTRY)
    finally:
        close_image(module)
    print("PASS checksum, unchanged call-through code, rel32 targets, and Windows x64 runtime function lookup")


def verify_guard(stage, layout):
    kernel = c.WinDLL("kernel32", use_last_error=True)
    get_image_base = configure(kernel, "GetModuleHandleW", c.c_void_p, c.c_wchar_p)
    alloc = configure(kernel, "VirtualAlloc", c.c_void_p, c.c_void_p, c.c_size_t, c.c_uint32, c.c_uint32)
    protect = configure(kernel, "VirtualProtect", c.c_int, c.c_void_p, c.c_size_t, c.c_uint32, c.POINTER(c.c_uint32))
    free = configure(kernel, "VirtualFree", c.c_int, c.c_void_p, c.c_size_t, c.c_uint32)
    flush = configure(kernel, "FlushInstructionCache", c.c_int, c.c_void_p, c.c_void_p, c.c_size_t)
    get_process = configure(kernel, "GetCurrentProcess", c.c_void_p)
    image_base = get_image_base(None)
    nt_header = image_base + c.c_uint32.from_address(image_base + 0x3C).value
    host_stamp = c.c_uint32.from_address(nt_header + 8).value
    host_size = c.c_uint32.from_address(nt_header + 0x50).value
    real_guard = (stage / "guard.bin").read_bytes()

    # Test entry sets the same hook inputs; its two exits check which branch ran
    # and whether the overwritten instructions were replayed on the correct path.
    prolog = bytes.fromhex(
        "55 53 56 41 56 41 57 48 81 ec 80 00 00 00 48 8b ec "
        "4c 8b f9 48 8b da 4d 8b f0 33 f6 48 c7 45 70 00 00 00 00"
    )
    epilog = bytes.fromhex("48 81 c4 80 00 00 00 41 5f 41 5e 5e 5b 5d c3")
    take_original = bytes.fromhex("48 3b 43 18 75 20 48 85 f6 75 1b 48 83 7d 70 00 75 14 b8 01 00 00 00")
    continue_hook = bytes.fromhex("49 3b f7 75 17 4c 39 7d 70 75 11 33 c0")
    bad_state = bytes.fromhex("b8 ff ff ff ff")
    original_exit = take_original + epilog + bad_state + epilog
    normal_exit = continue_hook + epilog + bad_state + epilog

    labels = layout["labels"]
    frame = c.create_string_buffer(0xA8)
    hook = c.create_string_buffer(0x28)
    function = c.create_string_buffer(0x130)
    expected_routine = image_base + 0x62C5090
    scenarios = [
        ("observed PBZ shape", 1, expected_routine, 11, 0x0C020400, 0x00100002, True, True, 1),
        ("original frame has no Code", 0, expected_routine, 11, 0x0C020400, 0x00100002, True, True, 0),
        ("another original handler", 1, expected_routine + 1, 11, 0x0C020400, 0x00100002, True, True, 0),
        ("another script length", 1, expected_routine, 12, 0x0C020400, 0x00100002, True, True, 0),
        ("another flags value", 1, expected_routine, 11, 0x0C020401, 0x00100002, True, True, 0),
        ("another argument shape", 1, expected_routine, 11, 0x0C020400, 0x00100003, True, True, 0),
        ("different executable timestamp", 1, expected_routine, 11, 0x0C020400, 0x00100002, False, True, 0),
        ("different executable size", 1, expected_routine, 11, 0x0C020400, 0x00100002, True, False, 0),
    ]
    for name, cursor, routine, script_length, flags, params, same_stamp, same_size, expected in scenarios:
        struct.pack_into("<Q", frame, 0x20, cursor)
        struct.pack_into("<Q", hook, 0x18, routine)
        struct.pack_into("<I", function, 0xB8, script_length)
        struct.pack_into("<II", function, 0x100, flags, params)
        guard = bytearray(real_guard)
        for old, new in ((0x6B072F6D, host_stamp ^ (not same_stamp)), (0x1D40B000, host_size ^ (not same_size))):
            marker = struct.pack("<I", old)
            assert guard.count(marker) == 1
            struct.pack_into("<I", guard, guard.index(marker), new)
        stub_offset = len(prolog)
        original_offset = stub_offset + len(guard)
        normal_offset = original_offset + len(original_exit)
        for label, target in (("JumpOriginal", original_offset), ("JumpContinue", normal_offset)):
            offset = labels[label]
            guard[offset:offset + 5] = jump(stub_offset + offset, target)
        code = prolog + guard + original_exit + normal_exit
        executable = alloc(None, len(code), 0x3000, 4)
        if not executable:
            raise c.WinError(c.get_last_error())
        try:
            c.memmove(executable, code, len(code))
            if not protect(executable, len(code), 0x20, c.byref(c.c_uint32())):
                raise c.WinError(c.get_last_error())
            assert flush(get_process(), executable, len(code))
            execute = c.WINFUNCTYPE(c.c_int, c.c_void_p, c.c_void_p, c.c_void_p)(executable)
            assert execute(frame, hook, function) == expected, name
        finally:
            free(executable, 0, 0x8000)
    print(f"PASS actual guard code on {len(scenarios)} execution paths")


def verify_updater(game_exe, input_dll, output, stage):
    archive_path = output / ZIP_NAME
    with TemporaryDirectory(dir=stage, prefix="qa-") as directory:
        root = Path(directory).resolve()
        assert root.is_relative_to(stage.resolve())
        package = root / "解压目录"
        with ZipFile(archive_path) as archive:
            assert archive.testzip() is None
            archive.extractall(package)
        manifest = json.loads((package / "FramePatch.json").read_text(encoding="ascii"))
        official = input_dll.read_bytes()
        patched = (stage / "UE4SS.dll").read_bytes()
        data = bytearray(official)
        for edit in manifest["edits"]:
            original = base64.b64decode(edit["original"], validate=True)
            edited = base64.b64decode(edit["patched"], validate=True)
            assert len(original) == len(edited)
            offset = edit["offset"]
            assert data[offset:offset + len(original)] == original
            data[offset:offset + len(original)] = edited
        assert data == patched

        game = root / "游戏目录/platform/steam/PBZ.exe"
        target = game.parent / "ue4ss/UE4SS.dll"
        target.parent.mkdir(parents=True)
        backup = target.with_name(target.name + ".pbz-frame-r1.original")
        other_mod = target.parent / "mods.txt"
        other_mod.write_bytes(b"ExampleMod : 1\r\n")
        command = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                   str(package / "Update-PbzFrameGuard.ps1"), "-GameExe", str(game)]

        def update(*options, success=True):
            result = subprocess.run(command + list(options), capture_output=True)
            if (result.returncode == 0) != success:
                raise RuntimeError((result.returncode, result.stdout, result.stderr))

        game.write_bytes(b"unsupported game")
        target.write_bytes(official)
        update(success=False)
        assert target.read_bytes() == official and not backup.exists()
        shutil.copyfile(game_exe, game)
        with game.open("rb") as stream:
            assert sha256_file(stream) == GAME_SHA
        target.write_bytes(b"alternate loader")
        update(success=False)
        assert target.read_bytes() == b"alternate loader"
        target.write_bytes(official)
        update()
        assert target.read_bytes() == patched and backup.read_bytes() == official
        update()
        assert target.read_bytes() == patched and backup.read_bytes() == official
        game.write_bytes(b"simulate a subsequent game update")
        update("-Restore")
        update("-Restore")
        assert target.read_bytes() == official and backup.read_bytes() == official
        assert other_mod.read_bytes() == b"ExampleMod : 1\r\n"
        assert not list(target.parent.glob(".pbz-frame-r1-*.tmp"))
    print("PASS shipped ZIP: unsupported game and DLL rejection, install, repeat, restore after game update, and file preservation")


def sha256_file(stream):
    digest = sha256()
    for block in iter(lambda: stream.read(4 * 1024 * 1024), b""):
        digest.update(block)
    return digest.hexdigest()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game_exe", type=Path)
    parser.add_argument("--loader", type=Path, required=True, help="Same original DLL as used for the build")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    stage = args.output / "stage"
    layout = json.loads((stage / "guard-layout.json").read_text(encoding="ascii"))
    verify_binary(stage, layout)
    verify_guard(stage, layout)
    verify_updater(args.game_exe, args.loader, args.output, stage)

"""Build a reversible delta for the exact UE4SS 4.0.0 Windows release DLL."""

import argparse
import base64
from hashlib import sha256
import json
from pathlib import Path
import struct
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

import pefile


HERE = Path(__file__).resolve().parent
PACKAGE = HERE / "package"
DEFAULT_OUTPUT = HERE.parents[1] / "build/ue4ss-400-frame-compat"
ZIP_NAME = "pbz-ue4ss-4.0.0-frame-compat-r1.zip"
LOADER_SHA = "3843d81a8280096b0de3c750eebf15507e374c250dc551cbf07e7be7acc1e2ba"
GAME_SHA = "044f0c0436ea59b09c542a06cf7efda6d79513c6694e8718c5dfff57745d4bf7"
HOOK_ENTRY = (0xB14990, 0xB154A5, 0x11DC7EC)
PATCH_SITE = 0xB14AEC
ORIGINAL_CALL = 0xB14CFC
ENTRY_BYTES = bytes.fromhex("49 8b f7 4c 89 7d 70")
CALL_BYTES = bytes.fromhex("4c 8b c6 49 8b d7 49 8b cc ff d0")


def compile_guard(assembler, stage):
    obj = stage / "FrameGuard.obj"
    subprocess.run([str(assembler), "/nologo", "/c", f"/Fo{obj}", str(HERE / "FrameGuard.asm")], check=True)
    data = obj.read_bytes()
    machine, sections, _, symbols, count, optional, _ = struct.unpack_from("<HHIIIHH", data)
    assert machine == 0x8664 and optional == 0, "Unexpected COFF format"
    for section in range(1, sections + 1):
        header = 20 + (section - 1) * 40
        if data[header:header + 8].split(b"$", 1)[0].rstrip(b"\0") == b".text":
            size, raw, _, _, relocations = struct.unpack_from("<IIIIH", data, header + 16)
            assert relocations == 0, "Unexpected assembler relocation"
            code = data[raw:raw + size]
            break
    else:
        raise ValueError("Missing assembler code section")

    values = {}
    strings = symbols + 18 * count
    index = 0
    while index < count:
        position = symbols + 18 * index
        name, value, symbol_section, _, storage, aux = struct.unpack_from("<8sIhHBB", data, position)
        if name[:4] == bytes(4):
            offset = strings + struct.unpack_from("<I", name, 4)[0]
            name = data[offset:data.index(b"\0", offset)]
        if symbol_section == section and storage == 2:
            values[name.rstrip(b"\0").decode("ascii")] = value
        index += 1 + aux
    assert values["FrameGuard"] == 0
    return bytearray(code[:values["FrameGuardEnd"]]), values


def jump(from_rva, to_rva):
    return b"\xe9" + struct.pack("<i", to_rva - (from_rva + 5))


def patch_image(image, code, symbols):
    assert sha256(image).hexdigest() == LOADER_SHA, "Unexpected UE4SS.dll build"
    pe = pefile.PE(data=image, fast_load=True)
    text = next(section for section in pe.sections if section.Name.rstrip(b"\0") == b".text")
    pdata = next(section for section in pe.sections if section.Name.rstrip(b"\0") == b".pdata")
    directory = pe.OPTIONAL_HEADER.DATA_DIRECTORY[3]
    assert directory.VirtualAddress == pdata.VirtualAddress and directory.Size == pdata.Misc_VirtualSize
    assert pe.OPTIONAL_HEADER.DATA_DIRECTORY[4].Size == 0, "Expected unsigned release DLL"
    assert pe.get_data(PATCH_SITE, len(ENTRY_BYTES)) == ENTRY_BYTES
    assert pe.get_data(ORIGINAL_CALL, len(CALL_BYTES)) == CALL_BYTES
    entries = list(struct.iter_unpack("<III", pe.get_data(directory.VirtualAddress, directory.Size)))
    assert HOOK_ENTRY in entries

    guard_rva = (text.VirtualAddress + text.Misc_VirtualSize + 15) & ~15
    unwind_rva = (guard_rva + len(code) + 3) & ~3
    for label, target in (("JumpOriginal", ORIGINAL_CALL), ("JumpContinue", PATCH_SITE + len(ENTRY_BYTES))):
        offset = symbols[label]
        assert code[offset] == 0xE9, "Expected a rel32 jump"
        code[offset:offset + 5] = jump(guard_rva + offset, target)

    parent_unwind = pe.get_data(HOOK_ENTRY[2], 4)
    # CHAININFO: the stub runs with the parent hook's frame already established.
    # The original call still takes place at its original PC and exception scope.
    unwind = bytes((0x21, 0, 0, parent_unwind[3])) + struct.pack("<III", *HOOK_ENTRY)
    end_rva = unwind_rva + len(unwind)
    assert entries[-1][1] <= guard_rva
    assert end_rva <= text.VirtualAddress + text.SizeOfRawData
    assert directory.Size + 12 <= pdata.SizeOfRawData
    assert not any(pe.get_data(guard_rva, end_rva - guard_rva))
    assert not any(pe.get_data(directory.VirtualAddress + directory.Size, 12))

    updates = [
        (pe.get_offset_from_rva(PATCH_SITE), jump(PATCH_SITE, guard_rva) + b"\x90\x90"),
        (pe.get_offset_from_rva(guard_rva), bytes(code).ljust(unwind_rva - guard_rva, b"\0") + unwind),
        (pdata.PointerToRawData + directory.Size, struct.pack("<III", guard_rva, guard_rva + len(code), unwind_rva)),
        (text.get_field_absolute_offset("Misc_VirtualSize"), struct.pack("<I", end_rva - text.VirtualAddress)),
        (pdata.get_field_absolute_offset("Misc_VirtualSize"), struct.pack("<I", directory.Size + 12)),
        (directory.get_field_absolute_offset("Size"), struct.pack("<I", directory.Size + 12)),
    ]
    patched = bytearray(image)
    for offset, after in updates:
        patched[offset:offset + len(after)] = after
    checksum_offset = pe.OPTIONAL_HEADER.get_field_absolute_offset("CheckSum")
    checksum = pefile.PE(data=patched, fast_load=True).generate_checksum()
    value = struct.pack("<I", checksum)
    patched[checksum_offset:checksum_offset + len(value)] = value
    updates.append((checksum_offset, value))

    print(f"Guard RVA {guard_rva:#x}, {len(code)} bytes, checksum {checksum:#x}")
    return bytes(patched), sorted(updates), guard_rva


def build(assembler, loader, output):
    original = loader.read_bytes()
    if sha256(original).hexdigest() != LOADER_SHA:
        raise ValueError("Supply the original UE4SS 4.0.0 (30afe5ff) UE4SS.dll")
    stage = output / "stage"
    stage.mkdir(parents=True, exist_ok=True)
    code, symbols = compile_guard(assembler, stage)
    patched, updates, guard_rva = patch_image(original, code, symbols)
    (stage / "UE4SS.dll").write_bytes(patched)
    (stage / "guard.bin").write_bytes(code)
    (stage / "guard-layout.json").write_text(json.dumps({"rva": guard_rva, "labels": symbols}), encoding="ascii")
    manifest = {
        "gameSha256": GAME_SHA,
        "originalSha256": LOADER_SHA,
        "patchedSha256": sha256(patched).hexdigest(),
        "edits": [
            {
                "offset": offset,
                "original": base64.b64encode(original[offset:offset + len(after)]).decode("ascii"),
                "patched": base64.b64encode(after).decode("ascii"),
            }
            for offset, after in updates
        ],
    }
    zip_path = output / ZIP_NAME
    with ZipFile(zip_path, "w", ZIP_DEFLATED) as archive:
        for file in sorted(PACKAGE.iterdir()):
            archive.write(file, file.name)
        archive.writestr("FramePatch.json", json.dumps(manifest, indent=2) + "\n")
    print(f"Patched loader SHA-256 {manifest['patchedSha256']}")
    print(zip_path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--assembler", type=Path, default=Path("ml64.exe"))
    parser.add_argument("--loader", type=Path, required=True, help="Original UE4SS 4.0.0 UE4SS.dll")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    build(args.assembler, args.loader, args.output)

"""Package, install and retire the independent 2.2 arena resources using temporary fixtures."""
from hashlib import sha256
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import assemble_checkpoint_210 as assembly


class ArenaComponentTests(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.runtime = self.root / "Package"
        self.source = self.root / "Components"
        self.source.mkdir()
        self.runtime.mkdir()
        (self.root / "config").mkdir()
        manifest = {}
        for stem in ("PBZArenaLimitsR1", "PBZArenaNoMedicineR1", "PBZArenaNoHitR2", "PBZArenaRegenR3",
                     "PBZArenaStatusR3", "PBZArenaStatusSpecialR3", "PBZArenaDodgeR3", "PBZArenaCostR3",
                     "PBZArenaStatusHudR4", "PBZArenaHudDataR4", "PBZArenaPalaceRegenR7"):
            for suffix in ("ucas", "utoc", "pak"):
                name = f"{stem}.{suffix}"
                content = name.encode()
                (self.source / name).write_bytes(content)
                manifest[name] = sha256(content).hexdigest()
        assembly.write_json(self.root / "config/ArenaComponents.json", manifest)
        assembly.write_json(self.runtime / "ArenaMaps.json", {"schemaVersion": 1, "settlementAudio": {}})
        bridges = {name: sha256(name.encode()).hexdigest() for name in ("PBZModFeaturesR1", "PBZFrostEventR3")}
        for name in bridges:
            directory = self.runtime / "LoaderBridges" / name
            directory.mkdir(parents=True)
            (directory / "main.js").write_bytes(name.encode())
        assembly.write_json(self.runtime / "LoaderBridges/Hashes.json", {"schemaVersion": 1, "files": bridges})
        with patch.object(assembly, "ROOT", self.root):
            assembly.add_arena_components(self.source, self.runtime)
        self.assertEqual(assembly.read_json(self.runtime / "ArenaMaps.json")["arenaComponents"], manifest)
        self.assertEqual(assembly.file_hashes(self.runtime / "ArenaMaps"), manifest)

    def test_incomplete_asset_family_rejected(self):
        path = self.root / "config/ArenaComponents.json"
        manifest = assembly.read_json(path)
        del manifest["PBZArenaHudDataR4.utoc"]
        assembly.write_json(path, manifest)
        with patch.object(assembly, "ROOT", self.root), self.assertRaises(ValueError):
            assembly.add_arena_components(self.source, self.runtime)

    @unittest.skipUnless(os.name == "nt" and shutil.which("powershell.exe"), "Windows installer test")
    def test_install_recovery_ownership_and_bridge_migration(self):
        old = self.root / "legacy-bridge-manifest.json"
        shutil.copyfile(self.runtime / "LoaderBridges/Hashes.json", old)
        assembly.use_native_status_hud(self.runtime)
        test = r"""
$ErrorActionPreference = 'Stop'
foreach ($name in 'ArenaMaps','PBZModLoaderBridges','PBZInstallRecovery') { . (Join-Path $env:PBZ_SCRIPTS ($name+'.ps1')) }
function Assert-OrdinaryPath($path) { if (!(Test-Path -LiteralPath $path)) { throw "missing: $path" } }
function Get-Hash($path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($path))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Assert-Hash($path,$value) { if ((Get-Hash $path) -cne $value) { throw "hash: $path" } }
function Ensure-Directory($path) { [void][IO.Directory]::CreateDirectory($path) }
function Assert-Contained($path,$parent) {
    if (![IO.Path]::GetFullPath($path).StartsWith([IO.Path]::GetFullPath($parent) + '\',[StringComparison]::OrdinalIgnoreCase)) { throw $path }
}
function Assert-NotRunning {}
function New-PbzTransactionDirectory($path) { Ensure-Directory $path }
function Copy-NewFile($source,$dest) { Ensure-Directory (Split-Path -Parent $dest); [IO.File]::Copy($source,$dest) }
function Move-PbzTransactionPath($source,$dest) {
    Assert-PbzJournalMove $source $dest $script:pbzTransactionRun
    [IO.File]::Move($source,$dest)
}
$runtimeRoot = $env:PBZ_RUNTIME
$installRoot = Join-Path $env:PBZ_SCRATCH 'Game'
$platform = Join-Path $installRoot 'platform'
$stateRoot = Join-Path $installRoot 'state'
$preferences = Join-Path $stateRoot 'prefs'
$profile = Join-Path $stateRoot 'profile'
$active = Join-Path $platform 'ue4ss'
$folder = Join-Path $installRoot 'ProjectPBZ/Content/Paks/~mods'
$script:pbzTransactionRun = Join-Path $installRoot 'backup'
$dataRoot = Join-Path $installRoot 'Data'
Ensure-Directory $dataRoot
$sections = [Security.AccessControl.AccessControlSections]::Access
$actualAcl = [IO.Directory]::GetAccessControl($dataRoot,$sections).GetSecurityDescriptorSddlForm($sections)
$step = [pscustomobject]@{kind='acl';target=$dataRoot;before='D:(A;;FR;;;SY)';after=$actualAcl+'(A;;FR;;;BU)'}
function Stop-PbzInstall($code,$message,$target) { throw $code }
$aclConflict = $false
try { Undo-PbzTransactionStep $step } catch { if ($_.Exception.Message -ne 'RECOVERY_CONFLICT') { throw }; $aclConflict = $true }
if (!$aclConflict -or [IO.Directory]::GetAccessControl($dataRoot,$sections).GetSecurityDescriptorSddlForm($sections) -cne $actualAcl) {
    throw 'unexpected rollback of an externally changed ACL'
}
$entries = '(A;OICI;0x1301bf;;;LA)(A;OICIID;FA;;;BA)'
if ((Get-PbzComparableJournalAcl ('D:AI'+$entries)) -cne ('D:'+$entries) -or
    (Get-PbzComparableJournalAcl ('D:PAI'+$entries)) -ceq ('D:'+$entries)) { throw 'ACL inheritance flags' }
$prior = [pscustomobject]@{}
$assets = Get-PbzArenaComponentPayload
if ($assets.Count -ne 33) { throw 'combined asset count' }
$nativeBridges = Get-PbzLoaderBridgePayload
if ($nativeBridges.Count -ne 1 -or !$nativeBridges.Contains('PBZModFeaturesR1')) { throw 'new bridges' }
$root = Join-Path $installRoot 'ProjectPBZ/PBZModLoader'
foreach ($f in 'mods.ini','../Content/JavaScript/PBZModLoader/bootstrap.js','../Content/JavaScript/PBZModLoader/manager.js') {
    $p = Join-Path $root $f
    Ensure-Directory (Split-Path -Parent $p)
    [IO.File]::WriteAllText($p,'pre-existing')
}
$frost = Join-Path $root 'mods/PBZFrostEventR3/main.js'
Ensure-Directory (Split-Path -Parent $frost)
Copy-Item (Join-Path $runtimeRoot 'LoaderBridges/PBZFrostEventR3/main.js') $frost
$oldHash = Get-Hash $frost
$unknown = New-PbzLoaderBridgeTransaction $prior $nativeBridges
if ($unknown.Files.Contains('PBZFrostEventR3')) { throw 'unowned Frost' }
$prior = [pscustomobject]@{loaderBridgeHashes=[pscustomobject]@{PBZFrostEventR3=$oldHash}}
[IO.File]::WriteAllText($frost,'custom')
$changed = New-PbzLoaderBridgeTransaction $prior $nativeBridges
if ($changed.Files.Contains('PBZFrostEventR3') -or [IO.File]::ReadAllText($frost) -ne 'custom') { throw 'modified Frost' }
Copy-Item (Join-Path $runtimeRoot 'LoaderBridges/PBZFrostEventR3/main.js') $frost -Force
$upgrade = New-PbzLoaderBridgeTransaction $prior $nativeBridges
$aliasedRun = Join-Path $installRoot 'staging\..\backup'
Assert-PbzJournalMove $frost (Join-Path $aliasedRun 'LoaderBridgesBefore/PBZFrostEventR3/main.js') $aliasedRun
Set-PbzLoaderBridgeTransaction $upgrade $script:pbzTransactionRun
if ((Test-Path -LiteralPath $frost) -or !(Test-Path -LiteralPath (Join-Path $root 'mods/PBZModFeaturesR1/main.js'))) { throw 'owned Frost upgrade' }
Assert-Hash (Join-Path $script:pbzTransactionRun 'LoaderBridgesBefore/PBZFrostEventR3/main.js') $oldHash
Copy-Item (Join-Path $env:PBZ_SCRATCH 'legacy-bridge-manifest.json') (Join-Path $runtimeRoot 'LoaderBridges/Hashes.json') -Force
if ((Get-PbzLoaderBridgePayload).Count -ne 2) { throw 'legacy companion manifest' }
$testPak = 'PBZArenaLimitsR1.ucas'
$target = Get-PbzMapTarget $folder $testPak
if ($target -ine (Join-Path $folder "PBZArenaLimitsR1/$testPak")) { throw 'rule destination' }
$hud = Get-PbzMapTarget $folder 'PBZArenaStatusHudR4.pak'
if ($hud -ine (Join-Path $folder 'PBZArenaStatusHud/PBZArenaStatusHudR4.pak')) { throw 'HUD destination' }
foreach ($path in ($target,$hud)) { Assert-PbzJournalDirectory (Split-Path -Parent $path) }
Ensure-Directory (Split-Path -Parent $target)
Copy-Item (Join-Path $runtimeRoot "ArenaMaps/$testPak") $target
$maps = New-PbzMapTransaction $prior $assets
if ($maps.Next.Count -ne ($assets.Count-1) -or !$maps.Borrowed.Contains($testPak)) { throw 'ownership' }
[IO.File]::WriteAllText($target,'changed after preflight')
$conflict = $false
try { Set-PbzMapTransaction $maps $script:pbzTransactionRun } catch { if ($_.Exception.Message -notlike 'hash:*') { throw }; $conflict = $true }
if (!$conflict -or (Test-Path -LiteralPath $hud)) { throw 'non-atomic borrowed change' }
Copy-Item (Join-Path $runtimeRoot "ArenaMaps/$testPak") $target -Force
Set-PbzMapTransaction $maps $script:pbzTransactionRun
foreach ($name in $assets.Keys) { Assert-Hash (Get-PbzMapTarget $folder $name) $assets[$name] }
$uninstall = $true
$clean = New-PbzMapTransaction ([pscustomobject]@{mapHashes=[pscustomobject]$maps.Next}) ([ordered]@{})
Set-PbzMapTransaction $clean $script:pbzTransactionRun
Assert-Hash $target $assets[$testPak]
if ((Test-Path -LiteralPath $hud) -or @(Get-ChildItem -LiteralPath $folder -File -Recurse).Count -ne 1) { throw 'uninstall ownership' }
"""
        env = dict(os.environ, PBZ_SCRIPTS=str(ROOT / "src/installer"), PBZ_SCRATCH=str(self.root),
                   PBZ_RUNTIME=str(self.runtime))
        subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                        "-Command", test], check=True, env=env)

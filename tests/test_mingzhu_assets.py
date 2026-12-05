"""Verify the private Mingzhu container bundle and ownership of pre-existing lab files."""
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


class MingzhuAssetsTest(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.source, self.runtime = self.root / "inputs", self.root / "package"
        self.source.mkdir()
        self.runtime.mkdir()
        assets = {}
        for name in assembly.read_json(ROOT / "config/MingzhuAssets.json"):
            data = name.encode("ascii")
            (self.source / name).write_bytes(data)
            assets[name] = sha256(data).hexdigest()
        (self.root / "config").mkdir()
        assembly.write_json(self.root / "config/MingzhuAssets.json", assets)
        assembly.write_json(self.runtime / "ArenaMaps.json", {"schemaVersion": 1, "settlementAudio": {}})

    def test_assembly_requires_verified_containers(self):
        with patch.object(assembly, "ROOT", self.root):
            assembly.add_mingzhu_assets(self.source, self.runtime)
            assets = assembly.read_json(self.runtime / "ArenaMaps.json")["mingzhuAssets"]
            self.assertEqual(assembly.file_hashes(self.runtime / "ArenaMaps"), assets)
            self.assertEqual(len(assets), 12)
            next(self.source.glob("*.ucas")).write_bytes(b"bad")
            with self.assertRaisesRegex(ValueError, "does not match"):
                assembly.add_mingzhu_assets(self.source, self.runtime)

    @unittest.skipUnless(os.name == "nt" and shutil.which("powershell.exe"), "Windows installer test")
    def test_existing_lab_files_and_journal_paths(self):
        with patch.object(assembly, "ROOT", self.root):
            assembly.add_mingzhu_assets(self.source, self.runtime)
        script = r"""
$ErrorActionPreference = 'Stop'
. (Join-Path $env:MZ_SCRIPTS 'ArenaMaps.ps1')
. (Join-Path $env:MZ_SCRIPTS 'PBZInstallRecovery.ps1')
. (Join-Path $env:MZ_SCRIPTS 'PBZInstallHealth.ps1')
function Assert-OrdinaryPath($path) { if (!(Test-Path -LiteralPath $path)) { throw $path } }
function Assert-Hash($path,$expected) { if ((Get-PbzFileSha256 $path) -ine $expected) { throw 'hash' } }
function Assert-Contained($path,$root) { if (!$path.StartsWith($root)) { throw $path } }
$runtimeRoot = $env:MZ_PACKAGE
$installRoot = Join-Path $env:MZ_TEMP 'game'
$folder = Join-Path $installRoot 'ProjectPBZ/Content/Paks/~mods'
$run = Join-Path $installRoot 'backup'
$platform = Join-Path $installRoot 'platform'
$prior = [pscustomobject]@{mapHashes=[pscustomobject]@{}}
$files = Get-PbzMingzhuAssetPayload
$name = 'PBZMingzhuJingYeR12.pak'
$target = Get-PbzMapTarget $folder $name
$empty = New-PbzMapTransaction $prior $files
if ($empty.Next.Count -ne 12 -or $target -ne (Join-Path $folder "PBZMingzhu31/$name")) { throw 'clean install' }
[void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
Copy-Item -LiteralPath (Join-Path $runtimeRoot "ArenaMaps/$name") -Destination $target
$existing = New-PbzMapTransaction $prior $files
if ($existing.Next.Count -ne 11 -or $existing.Next.Contains($name) -or $files.Count -ne 12) { throw 'lab ownership' }
$owned = [pscustomobject]@{mapHashes=[pscustomobject]@{$name=$files[$name]}}
$upgrade = New-PbzMapTransaction $owned $files
if ($upgrade.Next.Count -ne 12 -or $upgrade.Before.Count -ne 1) { throw 'upgrade ownership' }
Assert-PbzJournalMove (Join-Path $run "Work/Maps/$name") $target $run
Assert-PbzJournalMove $target (Join-Path $run "MapsBefore/$name") $run
$aliasedRun = Join-Path $installRoot 'staging\..\backup'
Assert-PbzJournalMove (Join-Path $aliasedRun "Work/Maps/$name") $target $aliasedRun
Assert-PbzJournalMove $target (Join-Path $aliasedRun "MapsBefore/$name") $aliasedRun
$wrongAssetRejected = $false
try { Assert-PbzJournalMove (Join-Path $aliasedRun 'Work/Maps/PBZMingzhuGuardR6.pak') $target $aliasedRun }
catch {
    if ((Get-PbzInstallError $_).code -ne 'RECOVERY_UNSAFE') { throw }
    $wrongAssetRejected = $true
}
if (!$wrongAssetRejected) { throw 'journal match must keep the asset name' }
function Assert-NotRunning {}
function Ensure-Directory($path) { [void][IO.Directory]::CreateDirectory($path) }
function New-PbzTransactionDirectory($path) { Ensure-Directory $path }
function Copy-NewFile($source,$dest) { Ensure-Directory (Split-Path -Parent $dest); [IO.File]::Copy($source,$dest) }
function Move-PbzTransactionPath($source,$dest) {
    Assert-PbzJournalMove $source $dest $script:pbzTransactionRun
    [IO.File]::Move($source,$dest)
}
$script:pbzTransactionRun = $run
Set-PbzMapTransaction $existing $run
foreach ($key in $files.Keys) { Assert-Hash (Get-PbzMapTarget $folder $key) $files[$key] }
$receipt = [pscustomobject]@{mapHashes=[pscustomobject]$existing.Next}
$uninstall = $true
$remove = New-PbzMapTransaction $receipt ([ordered]@{})
Set-PbzMapTransaction $remove $run
if (@(Get-ChildItem -LiteralPath (Split-Path -Parent $target) -File).Count -ne 1) { throw 'uninstall ownership' }
Assert-Hash $target $files[$name]
$uninstall = $false
[IO.File]::WriteAllText($target,'different')
try { $null = New-PbzMapTransaction $prior $files; throw 'accepted modified lab file' }
catch { if ($_.Exception.Message -ne 'hash') { throw } }
Write-Output 'Verified clean, shared, conflicting and journalled Mingzhu assets'
"""
        env = dict(os.environ, MZ_SCRIPTS=str(ROOT / "src/installer"), MZ_PACKAGE=str(self.runtime),
                   MZ_TEMP=str(self.root))
        subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                        "-Command", script], env=env, check=True)

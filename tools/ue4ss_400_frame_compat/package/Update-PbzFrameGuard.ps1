[CmdletBinding()]
param(
    [string] $GameExe,
    [switch] $Restore
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-BytesSha256([byte[]] $Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Get-FileSha256([string] $Path) {
    $stream = [IO.File]::OpenRead($Path)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
    finally {
        $sha.Dispose()
        $stream.Dispose()
    }
}

function Assert-GameClosed {
    if (Get-Process -Name PBZ -ErrorAction SilentlyContinue) {
        throw '请完全退出《影之刃零》，再运行本工具。'
    }
}

function Select-GameExe {
    Add-Type -AssemblyName System.Windows.Forms
    $picker = New-Object Windows.Forms.OpenFileDialog
    try {
        $picker.Title = '选择 Steam 游戏目录 platform\steam 下的 PBZ.exe'
        $picker.Filter = '影之刃零 (PBZ.exe)|PBZ.exe'
        if ($picker.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) { return $picker.FileName }
    } finally { $picker.Dispose() }
}

try {
    Assert-GameClosed
    if (!$GameExe) { $GameExe = Select-GameExe }
    if (!$GameExe) { exit 0 }

    $game = Get-Item -LiteralPath $GameExe
    if ($game.PSIsContainer -or $game.Name -ine 'PBZ.exe' -or
        $game.Directory.Name -ine 'steam' -or $game.Directory.Parent.Name -ine 'platform') {
        throw '请选择 Steam 游戏目录 platform\steam 下的 PBZ.exe。'
    }

    $manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'FramePatch.json') -Raw | ConvertFrom-Json
    if (!$Restore -and (Get-FileSha256 $game.FullName) -ne $manifest.gameSha256) {
        throw 'PBZ.exe 与本次内测支持的 Steam CL-304629 构建不一致。'
    }

    $target = Get-Item -LiteralPath (Join-Path $game.DirectoryName 'ue4ss\UE4SS.dll')
    if ($target.PSIsContainer -or $target.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'UE4SS.dll 的文件类型有误，请检查游戏的 UE4SS 安装。'
    }
    $backupPath = $target.FullName + '.pbz-frame-r1.original'
    $mutex = [Threading.Mutex]::new($false, 'Local\PBZ-UE4SS-400-Frame-R1')
    $locked = $false
    try {
        try { $locked = $mutex.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $locked = $true }
        if (!$locked) { throw '另一个兼容补丁工具正在运行。' }

        $desiredHash = if ($Restore) { $manifest.originalSha256 } else { $manifest.patchedSha256 }
        $expectedHash = if ($Restore) { $manifest.patchedSha256 } else { $manifest.originalSha256 }
        $bytes = [IO.File]::ReadAllBytes($target.FullName)
        $currentHash = Get-BytesSha256 $bytes
        if ($currentHash -eq $desiredHash) {
            if ($Restore) { Write-Host '当前已是原版 UE4SS 4.0.0。' }
            else { Write-Host 'UE4SS 4.0.0 兼容测试 R1 已安装。' }
            exit 0
        }
        if ($currentHash -ne $expectedHash) {
            throw "当前 UE4SS.dll 与本次内测支持的原版 4.0.0 或 R1 不匹配。SHA-256：$currentHash"
        }

        foreach ($edit in $manifest.edits) {
            $encoded = if ($Restore) { $edit.original } else { $edit.patched }
            $replacement = [Convert]::FromBase64String($encoded)
            [Buffer]::BlockCopy($replacement, 0, $bytes, [int] $edit.offset, $replacement.Length)
        }
        if ((Get-BytesSha256 $bytes) -ne $desiredHash) { throw '补丁校验失败，请重新解压。' }

        $createBackup = !$Restore -and !(Test-Path -LiteralPath $backupPath)
        if (!$Restore -and !$createBackup -and
            (Get-FileSha256 $backupPath) -ne $manifest.originalSha256) {
            throw '此前留下的 R1 原版备份校验失败，请核对备份文件。'
        }

        $temp = Join-Path $target.DirectoryName ('.pbz-frame-r1-' + [guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [IO.File]::WriteAllBytes($temp, $bytes)
            if ((Get-FileSha256 $temp) -ne $desiredHash) {
                throw '暂存文件校验失败。'
            }
            Assert-GameClosed
            if ((Get-FileSha256 $target.FullName) -ne $expectedHash) {
                throw 'UE4SS.dll 在操作期间发生变化，请重试。'
            }
            if ($createBackup) { [IO.File]::Replace($temp, $target.FullName, $backupPath) }
            else { [IO.File]::Replace($temp, $target.FullName, [NullString]::Value) }
        } finally {
            if (Test-Path -LiteralPath $temp -PathType Leaf) { Remove-Item -LiteralPath $temp }
        }

        if ($Restore) { Write-Host '已还原原版 UE4SS 4.0.0。' }
        else { Write-Host '已安装 UE4SS 4.0.0 兼容测试 R1。请从 Steam 正常启动。' }
    } finally {
        if ($locked) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}

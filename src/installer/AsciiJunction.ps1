function Get-PbzAsciiJunction([switch] $Skip) {
    if ($Skip) { return $false }
    $supported = $layout.Store -eq 'Steam' -and $layout.EntryRoot -ine $layout.InstallRoot -and
        $layout.EntryRoot -cnotmatch '[^\x20-\x7e]' -and $layout.InstallRoot -cmatch '[^\x00-\x7f]'
    if ($supported) {
        Initialize-PbzFileAccessProbe
        if ([PbzInstaller.FileAccessProbe]::GetACP() -ne 65001 -and
            (Test-Path -LiteralPath $checkpointManifestPath -PathType Leaf)) {
            $previousStage = $script:pbzInstallerStage
            $script:pbzInstallerStage = 'package'
            $checkpoint = Get-PbzCheckpointManifest
            $script:pbzInstallerStage = $previousStage
            if ($checkpoint.files.'ue4ss/Mods/PBZTestArena/Scripts/PBZRuntimePath.lua' -cmatch '^[a-f0-9]{64}$') { return $true }
        }
    }
    Assert-PbzLuaGamePath $layout
    return $false
}

function Assert-PbzAsciiJunction {
    if (!$asciiJunction) { return }
    if ((Resolve-PbzInstallRoot $layout.EntryRoot) -ine $layout.InstallRoot) {
        Stop-PbzInstall 'GAME_PATH_CHANGED' '英文联接的目标在检查后发生变化，请重新选择游戏目录。' $layout.EntryRoot
    }
}

function ConvertTo-PbzRuntimePath([string] $Path) {
    if (!$asciiJunction) { return $Path }
    Assert-Contained $Path $layout.InstallRoot
    $suffix = $Path.Substring($layout.InstallRoot.Length).TrimStart([char]'\')
    $pathForLua = Join-Path $layout.EntryRoot $suffix
    Assert-PbzPathLength $pathForLua
    return $pathForLua
}

function Get-PbzAsciiRuntimeConfig {
    if (!$asciiJunction) { return '' }
    Assert-PbzAsciiJunction
    return @"
    asciiEntryRoot = $(Lua-String $layout.EntryRoot),
    asciiInstallRoot = $(Lua-String $layout.InstallRoot),
    asciiEntryToken = "$([Guid]::NewGuid().ToString('N'))",
    asciiConfigSource = debug.getinfo(1, "S").source,
"@
}

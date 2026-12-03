# The standalone packages live under the game content root, outside UE4SS.
# Join their moves to the existing installer transaction and receipt.
function Get-PbzMapNames {
    foreach ($stem in @('zzz_PBZLakeUpperArenaTestR8_P','zzz_PBZMeiGuHuArenaTestR62_P')) {
        foreach ($extension in @('.pak','.utoc','.ucas')) { $stem + $extension }
    }
}

function Get-PbzSettlementAudioNames {
    foreach ($extension in @('.pak','.utoc','.ucas')) { 'zzz_PBZEndingR38_Audio_P' + $extension }
}

function Get-PbzMingzhuAssetNames {
    foreach ($ext in @('ucas','utoc','pak')) {
        foreach ($stem in @('PBZMingzhuGuardR6','PBZMingzhuHealR9','PBZMingzhuHealGrantR9','PBZMingzhuJingYeR12')) {
            "$stem.$ext"
        }
    }
}

$pbzArenaComponentFolders = [ordered]@{
    PBZArenaLimitsR1='PBZArenaLimitsR1'; PBZArenaNoMedicineR1='PBZArenaLimitsR1'; PBZArenaNoHitR2='PBZArenaLimitsR1'
    PBZArenaRegenR3='PBZArenaLimitsR1'; PBZArenaStatusR3='PBZArenaLimitsR1'; PBZArenaStatusSpecialR3='PBZArenaLimitsR1'
    PBZArenaDodgeR3='PBZArenaLimitsR1'; PBZArenaCostR3='PBZArenaLimitsR1'
    PBZArenaPalaceRegenR7='PBZArenaPalace'
    PBZArenaStatusHudR4='PBZArenaStatusHud'; PBZArenaHudDataR4='PBZArenaStatusHud'
}

# R4 and R5 CMD installs predate installer receipts for these two panel files.
$pbzPreviousHudPanel = @{
    'PBZArenaStatusHudR4.ucas'='8c5f3c29ca4b84216e3416e8d98a2db601b80b921ca1f343890dd1c2ac38f9ed'
    'PBZArenaStatusHudR4.utoc'='63b04b13bc3e9f50bcca05c042a77cad2fe07e2105059e84043e121eccd31268'
}

function Get-PbzArenaComponentNames {
    foreach ($ext in @('ucas','utoc','pak')) {
        foreach ($stem in $pbzArenaComponentFolders.Keys) { "$stem.$ext" }
    }
}

function Get-PbzMapTarget([string] $Folder, [string] $Name) {
    if ($Name -cin @('PBZArenaCore.ucas','PBZArenaCore.utoc','PBZArenaCore.pak')) { return Join-Path $Folder "PBZArenaCore/$Name" }
    if ($Name -cin @(Get-PbzMingzhuAssetNames)) { return Join-Path $Folder "PBZMingzhu31/$Name" }
    $subfolder = $pbzArenaComponentFolders[[IO.Path]::GetFileNameWithoutExtension($Name)]
    if ($subfolder) { return Join-Path $Folder "$subfolder/$Name" }
    return Join-Path $Folder $Name
}

function Get-PbzManagedMapNames {
    'PBZArenaCore.ucas','PBZArenaCore.utoc','PBZArenaCore.pak'
    Get-PbzMapNames
    Get-PbzMingzhuAssetNames
    Get-PbzArenaComponentNames
    # Early 2.0.0 receipts can own these files. Only track their removal and rollback.
    Get-PbzSettlementAudioNames
}

function Test-PbzArenaMapBase([string] $NativeProfile = 'reference-302256') {
    if ($NativeProfile -ceq 'steam-304629') {
        $indexHashes = @{
            'global.utoc' = '686bf649280d9b90ddb5ed42dbddf321ffb287fae01910644db90c012e1c7a30'
            'ProjectPBZ-Windows.utoc' = 'ea8597b2ac560a30bcf760593fdb8ce705ab796f76debb99d182587dc06516c4'
        }
    } elseif ($NativeProfile -cin @('reference-302256','legacy-301524')) {
        $manifest = Join-Path $runtimeRoot 'ArenaMaps.json'
        if (!(Test-Path -LiteralPath $manifest -PathType Leaf)) { return $false }
        Assert-OrdinaryPath $manifest
        $data = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8 | ConvertFrom-Json
        $indexHashes = $data.referenceBase
    } else {
        return $false
    }
    foreach ($name in @('global.utoc','ProjectPBZ-Windows.utoc')) {
        $expected = $indexHashes.$name
        $path = Join-Path $installRoot ('ProjectPBZ/Content/Paks/' + $name)
        if ($expected -cnotmatch '^[a-f0-9]{64}$' -or !(Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
        Assert-OrdinaryPath $path
        if ((Get-Hash $path) -cne $expected) { return $false }
    }
    return $true
}

function New-PbzMapTransaction($Prior, $Next) {
    $before = [ordered]@{}
    $ownedNext = [ordered]@{}
    $borrowed = [ordered]@{}
    foreach ($key in $Next.Keys) { $ownedNext[$key] = $Next[$key] }
    $folder = Join-Path $installRoot 'ProjectPBZ/Content/Paks/~mods'
    $names = @(Get-PbzManagedMapNames)
    $settlementAudioNames = @(Get-PbzSettlementAudioNames)
    $privateNames = @(Get-PbzMingzhuAssetNames) + @(Get-PbzArenaComponentNames)
    $coreNames = @('PBZArenaCore.ucas','PBZArenaCore.utoc','PBZArenaCore.pak')
    $privateNames += $coreNames
    $parked = [ordered]@{}
    $moves = @()
    if ($Next.Contains('PBZArenaCore.pak') -or $Prior.parkedCoreInputs) {
        $legacy = Get-PbzLegacyCoreHashes
        foreach ($row in @($Prior.parkedCoreInputs.PSObject.Properties)) {
            if (!$row) { continue }
            if (!$legacy.Contains($row.Name) -or $legacy[$row.Name] -cne $row.Value) { throw '旧核心组件备份记录无效。' }
            $parked[$row.Name] = $row.Value
        }
        foreach ($name in $legacy.Keys) {
            $src = Get-PbzMapTarget $folder $name
            $backup = $src + '.yanwu-r8-backup'
            $exists = Test-Path -LiteralPath $src
            $saved = Test-Path -LiteralPath $backup
            if ($parked.Contains($name)) {
                if (!$saved -and $exists) {
                    Assert-Hash $src $legacy[$name]
                    $parked.Remove($name)
                } else {
                    Assert-Hash $backup $legacy[$name]
                    if ($exists) { throw "旧核心组件与备份同时存在：$src" }
                    if ($Uninstall) { $moves += [pscustomobject]@{From=$backup;To=$src;Hash=$legacy[$name]} }
                    continue
                }
            }
            if ($Uninstall -or !$exists -or ($Prior.mapHashes -and $Prior.mapHashes.PSObject.Properties[$name])) { continue }
            if ($saved) { throw "旧核心组件备份已存在：$backup" }
            Assert-Hash $src $legacy[$name]
            $moves += [pscustomobject]@{From=$src;To=$backup;Hash=$legacy[$name]}
            $parked[$name] = $legacy[$name]
        }
    }
    foreach ($row in @($Prior.mapHashes.PSObject.Properties)) {
        if (!$row) { continue }
        if ($row.Name -cnotin $names -or $row.Value -cnotmatch '^[a-f0-9]{64}$') { throw '独立地图安装记录无效。' }
        $before[$row.Name] = $row.Value
    }
    foreach ($name in $names) {
        $target = Get-PbzMapTarget $folder $name
        if (!(Test-Path -LiteralPath $target)) { continue }
        if ($Next.Contains($name) -and $pbzPreviousHudPanel.ContainsKey($name)) {
            Assert-OrdinaryPath $target
            $current = Get-Hash $target
            if (!$before.Contains($name) -and $current -ceq $pbzPreviousHudPanel[$name] -and $current -cne $Next[$name]) {
                $before[$name] = $current
            } elseif ($before[$name] -ceq $pbzPreviousHudPanel[$name] -and $current -ceq $Next[$name]) {
                # The CMD already upgraded a panel recorded by the prior installer.
                $before[$name] = $current
            }
        }
        if ($before.Contains($name)) {
            if (!$Uninstall -and $Next.Contains($name) -and $name -cin $coreNames) {
                # Keep damaged owned bytes in the transaction backup so a same-version repair can replace them.
                Assert-OrdinaryPath $target
                $before[$name] = Get-Hash $target
            } else { Assert-Hash $target $before[$name] }
        }
        elseif ($name -cin $privateNames) {
            if ($Next.Contains($name)) {
                # A prior private test or another installation can own the identical resource.
                Assert-Hash $target $Next[$name]
                $borrowed[$name] = $Next[$name]
                $ownedNext.Remove($name)
            }
        }
        elseif (!$Uninstall -and ($name -cnotin $settlementAudioNames -or $Next.Contains($name))) {
            throw "独立地图已由旧内测或手动安装：$name。请先还原该内测或移走同名地图。"
        }
    }
    if (!$Uninstall) {
        foreach ($file in @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue)) {
            if ($file.Name -match '^zzz_PBZ(?:LakeUpperArena|MeiGuHuArena)Test.+_P\.(?:pak|utoc|ucas)$' -and $file.Name -cnotin $names) {
                throw "检测到旧版独立地图 $($file.Name)。请先还原对应内测。"
            }
        }
    }
    return [pscustomobject]@{Folder=$folder;Before=$before;Next=$ownedNext;Borrowed=$borrowed;
        Installed=[ordered]@{};Saved=[ordered]@{};Pending=[ordered]@{};LegacyMoves=$moves;Parked=$parked }
}

function Set-PbzMapTransaction($Maps, [string] $Run) {
    foreach ($name in $Maps.Borrowed.Keys) { Assert-Hash (Get-PbzMapTarget $Maps.Folder $name) $Maps.Borrowed[$name] }
    if (!$Maps.Before.Count -and !$Maps.Next.Count -and !$Maps.LegacyMoves.Count) { return }
    Assert-NotRunning
    foreach ($move in $Maps.LegacyMoves) {
        Assert-Hash $move.From $move.Hash
        if (Test-Path -LiteralPath $move.To) { throw "核心组件迁移位置被占用：$($move.To)" }
        Move-PbzTransactionPath $move.From $move.To
    }
    if ($Maps.Next.Count) { New-PbzTransactionDirectory $Maps.Folder }
    foreach ($name in @(Get-PbzManagedMapNames)) {
        $target = Get-PbzMapTarget $Maps.Folder $name
        if (!$Maps.Before.Contains($name) -and !$Maps.Next.Contains($name)) { continue }
        if ($Maps.Next.Contains($name)) {
            $pending = Join-Path (Get-PbzTransactionWork) ('Maps/' + $name)
            $Maps.Pending[$name] = $pending
            Copy-NewFile (Join-Path $runtimeRoot ('ArenaMaps/' + $name)) $pending
            Assert-Hash $pending $Maps.Next[$name]
        }
        if (Test-Path -LiteralPath $target) {
            if (!$Maps.Before.Contains($name)) { throw "独立地图在安装期间出现：$name" }
            Assert-Hash $target $Maps.Before[$name]
            $saved = Join-Path $Run ('MapsBefore/' + $name)
            Ensure-Directory (Split-Path -Parent $saved)
            Move-PbzTransactionPath $target $saved
            $Maps.Saved[$name] = $saved
        }
        if ($Maps.Next.Contains($name)) {
            New-PbzTransactionDirectory (Split-Path -Parent $target)
            Move-PbzTransactionPath $Maps.Pending[$name] $target
            $Maps.Installed[$name] = $Maps.Next[$name]
            $Maps.Pending.Remove($name)
            Assert-Hash $target $Maps.Next[$name]
        }
    }
}

function Get-PbzSettlementAudioPayload {
    $files = [ordered]@{}
    $path = Join-Path $runtimeRoot 'ArenaMaps.json'
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { return $files }
    Assert-OrdinaryPath $path
    $data = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if (!$data.settlementAudio -or !@($data.settlementAudio.PSObject.Properties).Count) { return $files }
    $names = @(Get-PbzSettlementAudioNames)
    if ($data.schemaVersion -ne 1 -or @($data.settlementAudio.PSObject.Properties).Count -ne $names.Count) {
        throw '浊梦结算配乐清单不完整，请重新解压安装包。'
    }
    foreach ($name in $names) {
        $expected = $data.settlementAudio.$name
        if ($expected -cnotmatch '^[a-f0-9]{64}$') { throw "浊梦结算配乐校验值无效：$name" }
        Assert-Hash (Join-Path $runtimeRoot ('ArenaMaps/' + $name)) $expected
        $files[$name] = $expected
    }
    return $files
}

function Get-PbzVerifiedAssetPayload([string] $Field, [string[]] $Names) {
    $files = [ordered]@{}
    $path = Join-Path $runtimeRoot 'ArenaMaps.json'
    Assert-OrdinaryPath $path
    $data = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $assets = $data.$Field
    if ($data.schemaVersion -ne 1 -or !$assets -or @($assets.PSObject.Properties).Count -ne $Names.Count) {
        throw "演武资源清单不完整，请重新解压安装包。$Field"
    }
    foreach ($name in $Names) {
        $expected = $assets.$name
        if ($expected -cnotmatch '^[a-f0-9]{64}$') { throw "演武资源校验值无效：$name" }
        Assert-Hash (Join-Path $runtimeRoot ('ArenaMaps/' + $name)) $expected
        $files[$name] = $expected
    }
    return $files
}

function Get-PbzMingzhuAssetPayload {
    Get-PbzVerifiedAssetPayload 'mingzhuAssets' @(Get-PbzMingzhuAssetNames)
}

function Get-PbzArenaComponentPayload {
    Get-PbzVerifiedAssetPayload 'arenaComponents' @(Get-PbzArenaComponentNames)
}

function Get-PbzConsolidatedPayload {
    $names = foreach ($stem in 'PBZArenaCore','PBZArenaStatusHudR4','PBZArenaHudDataR4') {
        foreach ($ext in 'ucas','utoc','pak') { "$stem.$ext" }
    }
    Get-PbzVerifiedAssetPayload 'arenaComponents' $names
}

function Get-PbzLegacyCoreHashes {
    $path = Join-Path $runtimeRoot 'ArenaMaps.json'
    Assert-OrdinaryPath $path
    $data = (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json).legacyCoreInputs
    $names = @(Get-PbzMingzhuAssetNames) + @(Get-PbzArenaComponentNames | Where-Object { $_ -notmatch '^PBZArena(StatusHud|HudData)' })
    if (@($data.PSObject.Properties).Count -ne $names.Count) { throw '旧核心组件迁移清单不完整。' }
    $result=[ordered]@{}
    foreach ($name in $names) {
        if ($data.$name -cnotmatch '^[a-f0-9]{64}$') { throw "旧核心组件迁移清单无效：$name" }
        $result[$name]=$data.$name
    }
    return $result
}

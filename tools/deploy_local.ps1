<#
.SYNOPSIS
    Deploys clean MerchantMaster runtime files to a local WoW Forever AddOns folder.
.DESCRIPTION
    Copies only allowlisted runtime addon files (respecting .pkgmeta exclusions)
    from this repository into the target MerchantMaster AddOns directory.
    Use -Clean to wipe the target directory before copying (or combine with
    -SkipCopy to wipe an old pre-modular folder cleanly before WowUp install).
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$TargetDir = "",
    [switch]$Clean,
    [switch]$SkipCopy
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-DefaultTargetDir {
    if ($env:MERCHANTMASTER_ADDONS_DIR) {
        return (Join-Path $env:MERCHANTMASTER_ADDONS_DIR "MerchantMaster")
    }
    foreach ($drive in @("C", "D", "E", "F", "G")) {
        $addonsRoot = [System.IO.Path]::Combine("${drive}:\", "Games", "Blizzard", "World of Warcraft", "_forever_", "Interface", "AddOns")
        if (Test-Path -LiteralPath $addonsRoot) {
            return (Join-Path $addonsRoot "MerchantMaster")
        }
    }
    $pf86 = ${env:ProgramFiles(x86)}
    if ($pf86) {
        $pfAddOns = Join-Path $pf86 "World of Warcraft"
        $pfAddOns = Join-Path $pfAddOns "_forever_"
        $pfAddOns = Join-Path $pfAddOns "Interface"
        $pfAddOns = Join-Path $pfAddOns "AddOns"
        if (Test-Path -LiteralPath $pfAddOns) {
            return (Join-Path $pfAddOns "MerchantMaster")
        }
    }
    return ""
}

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).Path

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
    $TargetDir = Resolve-DefaultTargetDir
    if ([string]::IsNullOrWhiteSpace($TargetDir)) {
        throw "Could not auto-detect WoW Forever Interface\AddOns\MerchantMaster. Pass -TargetDir explicitly or set MERCHANTMASTER_ADDONS_DIR."
    }
}

$fullTarget = [System.IO.Path]::GetFullPath($TargetDir)
if ($fullTarget.TrimEnd('\', '/') -eq $repoRoot.TrimEnd('\', '/')) {
    throw "TargetDir cannot be the repository root itself ($repoRoot)."
}
if ((Split-Path -Leaf $fullTarget) -ne "MerchantMaster") {
    throw "Safety check failed: TargetDir leaf folder must be 'MerchantMaster' (got '$fullTarget')."
}

if ($Clean -and (Test-Path -LiteralPath $fullTarget)) {
    $normTarget = $fullTarget.TrimEnd('\', '/') + '\'
    if ($repoRoot.StartsWith($normTarget, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to recursively delete ancestor of repository root: $fullTarget"
    }
    $targetItem = Get-Item -LiteralPath $fullTarget -Force
    if ($targetItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw "Refusing to recursively delete junction/symlink: $fullTarget"
    }
    if ($PSCmdlet.ShouldProcess($fullTarget, "Clean existing MerchantMaster target directory")) {
        Remove-Item -LiteralPath $fullTarget -Recurse -Force
    }
}

if ($SkipCopy) {
    Write-Output "DEPLOY_CLEAN_ONLY target=$fullTarget"
    exit 0
}

$runtimeItems = New-Object System.Collections.Generic.List[string]

$runtimeSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

$rootAllow = @("MerchantMaster.toc", "LICENSE", "THIRD_PARTY_LICENSES.md")
foreach ($name in $rootAllow) {
    $src = Join-Path $repoRoot $name
    if (-not (Test-Path -LiteralPath $src)) {
        throw "Missing required runtime file: $src"
    }
    if ($runtimeSeen.Add($name)) {
        $runtimeItems.Add($name)
    }
}

$tocPath = Join-Path $repoRoot "MerchantMaster.toc"
foreach ($rawLine in (Get-Content -LiteralPath $tocPath -Encoding UTF8)) {
    $line = $rawLine.Trim()
    if (-not $line -or $line.StartsWith("#")) { continue }
    $rel = $line -replace '/', '\'
    if ($rel.StartsWith('\') -or $rel -match '^[A-Za-z]:' -or $rel -match '(^|\\)\.\.(\\|$)') {
        throw "Unsafe path entry in MerchantMaster.toc: $line"
    }
    $src = Join-Path $repoRoot $rel
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        throw "Missing file declared in MerchantMaster.toc: $rel"
    }
    if ($runtimeSeen.Add($rel)) {
        $runtimeItems.Add($rel)
    }
}

$allowedAssetExts = @(".blp", ".tga", ".ttf", ".txt")
foreach ($dirName in @("Assets", "Textures")) {
    $dirPath = Join-Path $repoRoot $dirName
    if (Test-Path -LiteralPath $dirPath) {
        foreach ($f in (Get-ChildItem -LiteralPath $dirPath -Recurse -File | Sort-Object FullName)) {
            if ($allowedAssetExts -contains $f.Extension.ToLowerInvariant()) {
                $rel = $f.FullName.Substring($repoRoot.Length).TrimStart('\', '/')
                $runtimeItems.Add($rel)
            }
        }
    }
}

if ($PSCmdlet.ShouldProcess($fullTarget, "Copy $($runtimeItems.Count) runtime files")) {
    New-Item -ItemType Directory -Path $fullTarget -Force | Out-Null
    foreach ($rel in $runtimeItems) {
        $src = Join-Path $repoRoot $rel
        $dst = Join-Path $fullTarget $rel
        $dstDir = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $dstDir)) {
            New-Item -ItemType Directory -Path $dstDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $src -Destination $dst -Force
    }
    Write-Output "DEPLOY_LOCAL_OK target=$fullTarget files=$($runtimeItems.Count) clean=$($Clean.IsPresent)"
}

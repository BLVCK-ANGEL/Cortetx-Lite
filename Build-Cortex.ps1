[CmdletBinding()]
param(
    [string]$ZedArchive,
    [switch]$PrepareOnly,
    [switch]$Offline,
    [switch]$Run
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = $PSScriptRoot
$Revision = 'b5cd310b3b54dfc659fcc06453e6358843dfe216'
$Repo = 'https://github.com/zed-industries/zed.git'
$ArchiveUrl = "https://github.com/zed-industries/zed/archive/$Revision.zip"
$Vendor = Join-Path $Root 'vendor'
$Zed = Join-Path $Vendor 'zed'
$Patch = Join-Path $Root 'patches\gpui.patch'
$StampName = '.cortex-zed-revision'

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    # Windows PowerShell 5.1 may turn normal native stderr progress into an ErrorRecord.
    # The native process exit code, not the presence of stderr text, determines failure.
    $PreviousErrorPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Program @Arguments
        $ExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $PreviousErrorPreference
    }
    if ($ExitCode -ne 0) {
        throw "$Program exited with code $ExitCode."
    }
}

function Test-ZedTree {
    param([string]$Directory)
    foreach ($Required in @(
        'Cargo.toml',
        'crates\gpui\Cargo.toml',
        'crates\gpui_platform\Cargo.toml',
        'crates\gpui_windows\Cargo.toml'
    )) {
        if (-not (Test-Path -LiteralPath (Join-Path $Directory $Required) -PathType Leaf)) {
            return $false
        }
    }
    return $true
}

function Confirm-ZedRevision {
    param([string]$Directory)
    $GitDirectory = Join-Path $Directory '.git'
    $Stamp = Join-Path $Directory $StampName
    if (Test-Path -LiteralPath $GitDirectory) {
        $Head = (& git -C $Directory rev-parse HEAD).Trim()
        if ($LASTEXITCODE -ne 0 -or $Head -ne $Revision) {
            throw "The existing Zed checkout is not revision $Revision. Move it aside before retrying."
        }
    } elseif (Test-Path -LiteralPath $Stamp -PathType Leaf) {
        if ((Get-Content -LiteralPath $Stamp -Raw).Trim() -ne $Revision) {
            throw "The supplied Zed archive is not the pinned revision $Revision."
        }
    } else {
        throw "Cannot determine the revision of the existing Zed directory. Move it aside and specify -ZedArchive, or run this script with internet access."
    }
}

function Expand-PinnedArchive {
    param([string]$Archive, [string]$Stage)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $Zip = [System.IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        $Prefix = "zed-$Revision/"
        $Names = @($Zip.Entries | ForEach-Object { $_.FullName })
        if (@($Names | Where-Object { -not $_.StartsWith($Prefix, [StringComparison]::Ordinal) }).Count -ne 0) {
            throw "Archive must be the original pinned GitHub ZIP: $ArchiveUrl"
        }
        foreach ($Required in @('Cargo.toml','crates/gpui/Cargo.toml','crates/gpui_platform/Cargo.toml','crates/gpui_windows/Cargo.toml')) {
            if ($Names -cnotcontains ($Prefix + $Required)) { throw "Archive is missing $Required." }
        }
    } finally {
        $Zip.Dispose()
    }
    Write-Host "Extracting pinned Zed source from $Archive"
    [System.IO.Compression.ZipFile]::ExtractToDirectory($Archive, $Stage)
    return (Join-Path $Stage "zed-$Revision")
}

function Apply-CortexPatch {
    param([string]$Directory)
    # Do not let git discover a repository above an extracted vendor tree.
    $PreviousCeiling = $env:GIT_CEILING_DIRECTORIES
    $env:GIT_CEILING_DIRECTORIES = Split-Path -Parent $Directory
    try {
        # The reverse check distinguishes a fully applied patch from an incompatible Zed tree.
        $PreviousErrorPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'SilentlyContinue'
            & git -C $Directory apply --reverse --check --whitespace=nowarn $Patch 2>$null
            $AlreadyApplied = ($LASTEXITCODE -eq 0)
        } finally {
            $ErrorActionPreference = $PreviousErrorPreference
        }
        if ($AlreadyApplied) {
            Write-Host 'Cortex GPUI patch is already applied.'
            return
        }
        Invoke-Checked git @('-C', $Directory, 'apply', '--check', '--whitespace=nowarn', $Patch)
        Invoke-Checked git @('-C', $Directory, 'apply', '--whitespace=nowarn', $Patch)
        Invoke-Checked git @('-C', $Directory, 'apply', '--reverse', '--check', '--whitespace=nowarn', $Patch)
        Write-Host 'Cortex GPUI patch applied and verified.'
    } finally {
        $env:GIT_CEILING_DIRECTORIES = $PreviousCeiling
    }
}

Push-Location -LiteralPath $Root
try {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'Install Git for Windows first.' }
    if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) { throw 'Install Rust using rustup first.' }
    if (-not (Test-Path -LiteralPath $Patch -PathType Leaf)) { throw 'The required patches\gpui.patch file is missing.' }
    if (-not (Test-Path -LiteralPath $Vendor)) { New-Item -ItemType Directory -Path $Vendor | Out-Null }

    if (Test-Path -LiteralPath $Zed) {
        if (-not (Test-ZedTree $Zed)) {
            throw "Incomplete vendor\zed folder. Move it aside (do not delete your own work), then retry."
        }
        Confirm-ZedRevision $Zed
        Apply-CortexPatch $Zed
    } else {
        # Use a downloaded official archive if supplied; otherwise fetch exactly one Git revision.
        if (-not $ZedArchive -and $env:USERPROFILE) {
            $Candidate = Join-Path $env:USERPROFILE "Downloads\zed-$Revision.zip"
            if (Test-Path -LiteralPath $Candidate -PathType Leaf) { $ZedArchive = $Candidate }
        }
        if ($ZedArchive) {
            $ZedArchive = (Resolve-Path -LiteralPath $ZedArchive).Path
        } elseif ($Offline) {
            throw "GPUI is not installed. Run without -Offline to fetch it automatically, or use -ZedArchive with $ArchiveUrl."
        }

        # Stage the dependency before changing vendor/zed. Failure leaves the existing project intact.
        $Stage = Join-Path $Vendor ('.cortex-zed-bootstrap-' + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $Stage | Out-Null
        if ($ZedArchive) {
            $Checkout = Expand-PinnedArchive $ZedArchive $Stage
        } else {
            Write-Host "Fetching Zed revision $Revision (internet access required)."
            $Checkout = Join-Path $Stage 'zed'
            New-Item -ItemType Directory -Path $Checkout | Out-Null
            try {
                Invoke-Checked git @('-C', $Checkout, 'init')
                Invoke-Checked git @('-C', $Checkout, 'remote', 'add', 'origin', $Repo)
                Invoke-Checked git @('-C', $Checkout, 'fetch', '--depth', '1', '--filter=blob:none', 'origin', $Revision)
                Invoke-Checked git @('-C', $Checkout, 'checkout', '--detach', 'FETCH_HEAD')
                Confirm-ZedRevision $Checkout
            } catch {
                # Use GitHub's official source ZIP for the very same commit if shallow Git fetch fails.
                Write-Warning "Git fetch failed; trying the official pinned ZIP. $($_.Exception.Message)"
                $FetchedArchive = Join-Path $Stage "zed-$Revision.zip"
                try {
                    Invoke-WebRequest -Uri $ArchiveUrl -OutFile $FetchedArchive -UseBasicParsing -TimeoutSec 600
                    $Checkout = Expand-PinnedArchive $FetchedArchive $Stage
                } catch {
                    throw "Both official download methods failed. Check internet access to GitHub. You can use -ZedArchive with the pinned ZIP. Details: $_"
                }
            }
        }
        if (-not (Test-ZedTree $Checkout)) { throw 'The downloaded checkout is incomplete.' }
        Apply-CortexPatch $Checkout
        # Archive identity is its official pinned directory and successful patch check; Git checkouts also verify HEAD.
        Set-Content -LiteralPath (Join-Path $Checkout $StampName) -Value $Revision -Encoding ascii
        $ResolvedCheckout = (Resolve-Path -LiteralPath $Checkout).Path
        $ResolvedVendor = (Resolve-Path -LiteralPath $Vendor).Path
        $Prefix = $ResolvedVendor.TrimEnd('\') + '\'
        if (-not $ResolvedCheckout.StartsWith($Prefix, [StringComparison]::OrdinalIgnoreCase) -or
            -not $Zed.StartsWith($Prefix, [StringComparison]::OrdinalIgnoreCase) -or
            (Test-Path -LiteralPath $Zed)) {
            throw 'Unsafe dependency staging path or conflicting destination.'
        }
        Move-Item -LiteralPath $ResolvedCheckout -Destination $Zed
        Write-Host "GPUI installed at $Zed"
        # The now-empty staging folder may safely remain; the source ZIP excludes it.
    }

    if (-not (Test-ZedTree $Zed)) { throw 'GPUI dependency verification failed.' }
    if ($PrepareOnly) { return }

    # Keep every dependency pinned by Cargo.lock. Online operation is needed for crates not already cached.
    $env:CARGO_NET_GIT_FETCH_WITH_CLI = 'true'
    if (-not $env:LIBCLANG_PATH) {
        $DefaultClang = 'C:\Program Files\LLVM\bin'
        if (Test-Path -LiteralPath (Join-Path $DefaultClang 'libclang.dll')) {
            $env:LIBCLANG_PATH = $DefaultClang
        }
    }
    $BuildArgs = @('build', '--release', '-p', 'cortex', '--bin', 'cortex', '--locked')
    if ($Offline) { $BuildArgs += '--offline' }
    Invoke-Checked cargo $BuildArgs
    $Executable = Join-Path $Root 'target\release\cortex.exe'
    if (-not (Test-Path -LiteralPath $Executable -PathType Leaf)) {
        throw "Cargo returned success but did not produce $Executable."
    }
    Write-Host "Build complete: $Executable"
    if ($Run) { & $Executable }
} finally {
    Pop-Location
}

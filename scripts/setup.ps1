param([switch]$Force)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$atlasWebp = Join-Path $projectRoot 'spritesheet.webp'
$assetsDir = Join-Path $projectRoot 'assets\generated'
$atlasPng = Join-Path $assetsDir 'spritesheet.png'
$converterPage = Join-Path $projectRoot 'tools\convert-atlas.html'

function Test-AtlasPng {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    Add-Type -AssemblyName System.Drawing
    $bitmap = $null
    try {
        $bitmap = [System.Drawing.Image]::FromFile($Path)
        return ($bitmap.Width -eq 1536 -and $bitmap.Height -eq 2288)
    } catch { return $false }
    finally { if ($null -ne $bitmap) { $bitmap.Dispose() } }
}

if (-not (Test-Path -LiteralPath $atlasWebp)) { throw "Missing source atlas: $atlasWebp" }
if ((-not $Force) -and (Test-AtlasPng -Path $atlasPng)) { return }

$edgeCandidates = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
    (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
    (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\Application\msedge.exe')
)
$edge = $edgeCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge was not found. It is needed once to convert the WebP atlas to a local PNG.' }
if (-not (Test-Path -LiteralPath $converterPage)) { throw "Missing converter page: $converterPage" }

New-Item -ItemType Directory -Path $assetsDir -Force | Out-Null
$profileDir = Join-Path $projectRoot ('.edge-profile-' + $PID)
$profileFull = [System.IO.Path]::GetFullPath($profileDir)
$rootFull = [System.IO.Path]::GetFullPath($projectRoot).TrimEnd('\') + '\'

try {
    New-Item -ItemType Directory -Path $profileFull -Force | Out-Null
    $pageUrl = ([System.Uri]::new([System.IO.Path]::GetFullPath($converterPage))).AbsoluteUri
    $arguments = @(
        '--headless=new', '--disable-gpu', '--disable-breakpad', '--disable-crash-reporter',
        '--no-first-run', '--no-default-browser-check', '--hide-scrollbars', '--force-device-scale-factor=1',
        '--window-size=1536,2288', '--default-background-color=00000000',
        '--run-all-compositor-stages-before-draw', '--virtual-time-budget=2000',
        ('--user-data-dir=' + $profileFull), ('--crash-dumps-dir=' + (Join-Path $profileFull 'Crashpad')),
        ('--screenshot=' + $atlasPng), $pageUrl
    )
    $edgeProcess = Start-Process -FilePath $edge -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    $deadline = [DateTime]::UtcNow.AddSeconds(12)
    while ((-not (Test-Path -LiteralPath $atlasPng)) -and ([DateTime]::UtcNow -lt $deadline)) { Start-Sleep -Milliseconds 200 }
    if (-not (Test-AtlasPng -Path $atlasPng)) {
        throw "The local atlas conversion did not produce a valid 1536x2288 PNG (Edge exit code $($edgeProcess.ExitCode))."
    }
}
finally {
    if ($profileFull.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $profileFull)) {
        Remove-Item -LiteralPath $profileFull -Recurse -Force -ErrorAction SilentlyContinue
    }
}

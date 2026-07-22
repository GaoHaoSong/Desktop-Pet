param(
    [switch]$StopRunningPet,
    [switch]$SkipValidation
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$configPath = Join-Path $projectRoot 'dist\pet.config.json'
$config = if (Test-Path -LiteralPath $configPath) { Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
$appName = if ($config -and $config.name) { [string]$config.name } else { 'CodexDesktopPet' }
foreach ($invalidCharacter in [IO.Path]::GetInvalidFileNameChars()) {
    $appName = $appName.Replace([string]$invalidCharacter, '_')
}
$appName = $appName.Trim().TrimEnd('.')
if (-not $appName) { $appName = 'CodexDesktopPet' }
$outputName = $appName + '.exe'
$output = Join-Path $projectRoot $outputName
$activeNamePath = Join-Path $projectRoot 'dist\active-exe-name.txt'

$source = Join-Path $projectRoot 'src\CodexDesktopPet.cs'
$atlas = Join-Path $projectRoot 'assets\generated\spritesheet.png'
$icon = Join-Path $projectRoot 'assets\generated\pet.ico'
New-Item -ItemType Directory -Path (Split-Path -Parent $configPath) -Force | Out-Null

if (Test-Path -LiteralPath $activeNamePath) {
    $oldOutputName = (Get-Content -LiteralPath $activeNamePath -Raw).Trim()
    if ($oldOutputName -and $oldOutputName -ne $outputName -and $oldOutputName -match '\.exe$') {
        $oldOutput = Join-Path $projectRoot $oldOutputName
        $rootPrefix = ([IO.Path]::GetFullPath($projectRoot)).TrimEnd('\') + '\'
        if (([IO.Path]::GetFullPath($oldOutput)).StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            Remove-Item -LiteralPath $oldOutput -Force -ErrorAction SilentlyContinue
        }
    }
}

if (-not (Test-Path -LiteralPath $atlas)) {
    & (Join-Path $PSScriptRoot 'setup.ps1')
}
if (-not (Test-Path -LiteralPath $atlas)) { throw 'assets/generated/spritesheet.png is missing.' }

& (Join-Path $PSScriptRoot 'create-icon.ps1') -AtlasPath $atlas -OutputPath $icon
if (-not (Test-Path -LiteralPath $icon)) { throw 'assets/generated/pet.ico was not created.' }

$outputFullPath = [IO.Path]::GetFullPath($output)
$processName = [IO.Path]::GetFileNameWithoutExtension($outputName)
$running = @(Get-Process -Name $processName -ErrorAction SilentlyContinue | Where-Object {
    try {
        [string]::Equals([IO.Path]::GetFullPath($_.Path), $outputFullPath, [StringComparison]::OrdinalIgnoreCase)
    }
    catch { $false }
})
if ($running.Count -gt 0) {
    if (-not $StopRunningPet) {
        throw "This project's $outputName is running. Exit it from the tray or rebuild with -StopRunningPet."
    }

    Write-Output 'Stopping this project''s running desktop pet...'
    $running | Stop-Process -Force
    $deadline = [DateTime]::UtcNow.AddSeconds(5)
    do {
        Start-Sleep -Milliseconds 100
        $stillRunning = @($running | Where-Object { Get-Process -Id $_.Id -ErrorAction SilentlyContinue })
    } while ($stillRunning.Count -gt 0 -and [DateTime]::UtcNow -lt $deadline)
    if ($stillRunning.Count -gt 0) { throw "Could not stop the running $outputName. Exit it manually and try again." }
}

if (-not $SkipValidation) {
    & (Join-Path $PSScriptRoot 'validate-pet.ps1') -Path $atlas
}

$compilerCandidates = @(
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe',
    'C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe'
)
$compiler = $compilerCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $compiler) { throw 'The .NET Framework C# compiler (csc.exe) was not found.' }

$references = @(
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\WPF\PresentationFramework.dll',
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\WPF\PresentationCore.dll',
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\WPF\WindowsBase.dll',
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\System.Xaml.dll',
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\System.Windows.Forms.dll',
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\System.Drawing.dll',
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\System.Web.Extensions.dll'
)

if (-not (Test-Path -LiteralPath $references[0])) {
    $references = $references | ForEach-Object { $_ -replace 'Framework64', 'Framework' }
}
foreach ($reference in $references) {
    if (-not (Test-Path -LiteralPath $reference)) { throw "Missing framework reference: $reference" }
}

$logOut = Join-Path $PSScriptRoot 'build-exe.stdout.log'
$logErr = Join-Path $PSScriptRoot 'build-exe.stderr.log'
Remove-Item -LiteralPath $logOut,$logErr -Force -ErrorAction SilentlyContinue

$arguments = @(
    '/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', '/debug-',
    ('/win32icon:"' + $icon + '"'),
    ('/out:"' + $output + '"'),
    ('/resource:"' + $atlas + '",CodexDesktopPet.Atlas.png'),
    ('/resource:"' + $configPath + '",CodexDesktopPet.Config.json'),
    ('"' + $source + '"')
)
$arguments += $references | ForEach-Object { '/reference:"' + $_ + '"' }

$process = Start-Process -FilePath $compiler -ArgumentList $arguments -WorkingDirectory $projectRoot -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $logOut -RedirectStandardError $logErr
if ($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $output)) {
    if (Test-Path -LiteralPath $logOut) { Get-Content -LiteralPath $logOut }
    if (Test-Path -LiteralPath $logErr) { Get-Content -LiteralPath $logErr }
    throw "EXE build failed with exit code $($process.ExitCode)."
}

Remove-Item -LiteralPath $logOut,$logErr -Force -ErrorAction SilentlyContinue
Set-Content -LiteralPath $activeNamePath -Value $outputName -Encoding UTF8
$legacyOutput = Join-Path $projectRoot 'dist\CodexDesktopPet.exe'
Remove-Item -LiteralPath $legacyOutput -Force -ErrorAction SilentlyContinue
Write-Output "Built $output"

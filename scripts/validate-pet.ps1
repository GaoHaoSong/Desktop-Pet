param(
    [string]$Path = (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\generated\spritesheet.png'),
    [string]$ReportPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$expectedFrames = @(6, 8, 8, 4, 5, 8, 6, 6, 6, 8, 8)
$extendedNeutralLookFrame = @(0, 6)
$errors = New-Object System.Collections.Generic.List[string]
$visibleCells = New-Object 'bool[,]' 11, 8
$source = $null
$bitmap = $null
$data = $null

try {
    if (-not (Test-Path -LiteralPath $Path)) { throw "Atlas not found: $Path" }
    $source = [System.Drawing.Image]::FromFile($Path)
    if ($source.Width -ne 1536 -or $source.Height -ne 2288) {
        [void]$errors.Add("Atlas must be 1536x2288, got $($source.Width)x$($source.Height).")
    }

    $bitmap = New-Object System.Drawing.Bitmap(1536, 2288, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try { $graphics.DrawImage($source, 0, 0, 1536, 2288) } finally { $graphics.Dispose() }

    $rect = New-Object System.Drawing.Rectangle(0, 0, 1536, 2288)
    $data = $bitmap.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = [Math]::Abs($data.Stride)
    $bytes = New-Object byte[] ($stride * 2288)
    [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)

    for ($row = 0; $row -lt 11; $row++) {
        for ($column = 0; $column -lt 8; $column++) {
            $visible = $false
            $startX = $column * 192
            $startY = $row * 208
            for ($y = $startY; $y -lt ($startY + 208) -and -not $visible; $y++) {
                $offset = ($y * $stride) + ($startX * 4) + 3
                for ($x = 0; $x -lt 192; $x++) {
                    if ($bytes[$offset + ($x * 4)] -gt 0) { $visible = $true; break }
                }
            }

            $visibleCells[$row, $column] = $visible
        }
    }

    $isV1Compatible = $true
    $isV2Compatible = $true
    for ($row = 0; $row -lt 11; $row++) {
        for ($column = 0; $column -lt 8; $column++) {
            $shouldBeVisibleV1 = $row -lt 9 -and $column -lt $expectedFrames[$row]
            $shouldBeVisibleV2 = $column -lt $expectedFrames[$row] -or ($row -eq $extendedNeutralLookFrame[0] -and $column -eq $extendedNeutralLookFrame[1])
            if ($visibleCells[$row, $column] -ne $shouldBeVisibleV1) { $isV1Compatible = $false }
            if ($visibleCells[$row, $column] -ne $shouldBeVisibleV2) { $isV2Compatible = $false }
        }
    }

    if (-not $isV1Compatible -and -not $isV2Compatible) {
        for ($row = 0; $row -lt 11; $row++) {
            for ($column = 0; $column -lt 8; $column++) {
                $shouldBeVisible = $column -lt $expectedFrames[$row] -or ($row -eq $extendedNeutralLookFrame[0] -and $column -eq $extendedNeutralLookFrame[1])
                if ($shouldBeVisible -and -not $visibleCells[$row, $column]) { [void]$errors.Add("Required cell row $row column $column is empty.") }
                if (-not $shouldBeVisible -and $visibleCells[$row, $column]) { [void]$errors.Add("Unused cell row $row column $column is not transparent.") }
            }
        }
    }

    $report = [ordered]@{
        ok = $errors.Count -eq 0
        file = [IO.Path]::GetFullPath($Path)
        width = $source.Width
        height = $source.Height
        columns = 8
        rows = 11
        cellWidth = 192
        cellHeight = 208
        spriteLayout = if ($isV2Compatible) { 'v2-8x11' } elseif ($isV1Compatible) { 'v1-8x9-compatibility' } else { 'invalid' }
        cursorLookAvailable = $isV2Compatible
        errors = @($errors)
    }
    if ($ReportPath) {
        $reportDirectory = Split-Path -Parent $ReportPath
        if ($reportDirectory) { New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null }
        $report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
    }
    if ($errors.Count -gt 0) { throw ($errors -join [Environment]::NewLine) }
    if ($isV1Compatible) { Write-Output 'LOCAL_ATLAS_VALIDATION_OK (8x9 compatibility mode; cursor look disabled)' }
    else { Write-Output 'LOCAL_ATLAS_VALIDATION_OK (8x11 v2)' }
}
finally {
    if ($null -ne $data -and $null -ne $bitmap) { $bitmap.UnlockBits($data) }
    if ($null -ne $bitmap) { $bitmap.Dispose() }
    if ($null -ne $source) { $source.Dispose() }
}

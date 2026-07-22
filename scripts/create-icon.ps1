param(
    [Parameter(Mandatory = $true)][string]$AtlasPath,
    [Parameter(Mandatory = $true)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$source = $null
$fileStream = $null
$writer = $null

try {
    $source = New-Object System.Drawing.Bitmap($AtlasPath)
    if ($source.Width -ne 1536 -or $source.Height -ne 2288) {
        throw "The converted atlas must be 1536x2288, got $($source.Width)x$($source.Height)."
    }

    $entries = New-Object System.Collections.ArrayList
    foreach ($size in @(16, 24, 32, 48, 64, 128, 256)) {
        $target = $null
        $graphics = $null
        $pngStream = $null
        try {
            $target = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $graphics = [System.Drawing.Graphics]::FromImage($target)
            $graphics.Clear([System.Drawing.Color]::Transparent)
            $graphics.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
            $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
            $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
            $destination = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
            $sourceFrame = New-Object System.Drawing.Rectangle(0, 0, 192, 208)
            $graphics.DrawImage($source, $destination, $sourceFrame, [System.Drawing.GraphicsUnit]::Pixel)
            $graphics.Dispose()
            $graphics = $null

            $pngStream = New-Object IO.MemoryStream
            $target.Save($pngStream, [System.Drawing.Imaging.ImageFormat]::Png)
            [void]$entries.Add([pscustomobject]@{ Size = $size; Data = $pngStream.ToArray() })
        }
        finally {
            if ($null -ne $pngStream) { $pngStream.Dispose() }
            if ($null -ne $graphics) { $graphics.Dispose() }
            if ($null -ne $target) { $target.Dispose() }
        }
    }

    $outputDirectory = Split-Path -Parent $OutputPath
    if ($outputDirectory) { New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null }
    $fileStream = [IO.File]::Open($OutputPath, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
    $writer = New-Object IO.BinaryWriter($fileStream)

    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$entries.Count)
    $dataOffset = 6 + (16 * $entries.Count)
    foreach ($entry in $entries) {
        $dimension = if ($entry.Size -eq 256) { [byte]0 } else { [byte]$entry.Size }
        $writer.Write($dimension)
        $writer.Write($dimension)
        $writer.Write([byte]0)
        $writer.Write([byte]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$entry.Data.Length)
        $writer.Write([uint32]$dataOffset)
        $dataOffset += $entry.Data.Length
    }
    foreach ($entry in $entries) {
        $writer.Write([byte[]]$entry.Data)
    }
}
finally {
    if ($null -ne $writer) { $writer.Dispose() }
    elseif ($null -ne $fileStream) { $fileStream.Dispose() }
    if ($null -ne $source) { $source.Dispose() }
}

param([switch]$SelfTest)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

$createdNew = $false
$mutexName = if ($SelfTest) { 'Local\CodexDesktopPetSelfTest-' + $PID } else { 'Local\CodexDesktopPet' }
$mutex = New-Object System.Threading.Mutex($true, $mutexName, [ref]$createdNew)
if (-not $createdNew) { return }

$script:NotifyIcon = $null
$script:Timer = $null

try {
    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase
    Add-Type -AssemblyName System.Xaml
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    Add-Type @'
using System;
using System.Runtime.InteropServices;

public static class PetNativeMethods
{
    public const int GWL_EXSTYLE = -20;
    public const int WS_EX_TRANSPARENT = 0x00000020;

    [DllImport("user32.dll")]
    public static extern int GetWindowLong(IntPtr hWnd, int nIndex);

    [DllImport("user32.dll")]
    public static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);
}
'@

    $configPath = Join-Path $PSScriptRoot 'pet.config.json'
    $config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $localePath = Join-Path $PSScriptRoot 'locale.zh-CN.json'
    $locale = Get-Content -LiteralPath $localePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $appName = if ($config.name) { [string]$config.name } else { [string]$locale.appName }
    $atlasPath = Join-Path $projectRoot 'assets\generated\spritesheet.png'

    if (-not (Test-Path -LiteralPath $atlasPath)) { & (Join-Path $projectRoot 'scripts\setup.ps1') }
    if (-not (Test-Path -LiteralPath $atlasPath)) { throw 'The PNG atlas is unavailable after setup.' }

    [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" ResizeMode="NoResize" AllowsTransparency="True"
        Background="Transparent" ShowInTaskbar="False" SnapsToDevicePixels="True"
        Focusable="False">
    <Grid Background="Transparent">
        <Image Name="PetImage" Stretch="Fill" SnapsToDevicePixels="True"
               RenderOptions.BitmapScalingMode="NearestNeighbor" />
    </Grid>
</Window>
'@

    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $window = [System.Windows.Markup.XamlReader]::Load($reader)
    $petImage = $window.FindName('PetImage')

    $script:Scale = [double]$config.scale
    $script:CellWidth = 192
    $script:CellHeight = 208
    $window.Width = $script:CellWidth * $script:Scale
    $window.Height = $script:CellHeight * $script:Scale
    $window.Topmost = [bool]$config.alwaysOnTop
    $window.Title = $appName

    $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
    $bitmap.BeginInit()
    $bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $bitmap.UriSource = [System.Uri]::new($atlasPath)
    $bitmap.EndInit()
    $bitmap.Freeze()

    $lookArea = New-Object System.Windows.Int32Rect(0, (9 * $script:CellHeight), (8 * $script:CellWidth), (2 * $script:CellHeight))
    $lookBitmap = New-Object System.Windows.Media.Imaging.FormatConvertedBitmap($bitmap, [System.Windows.Media.PixelFormats]::Bgra32, $null, 0.0)
    $lookStride = $lookArea.Width * 4
    $lookPixels = New-Object byte[] ($lookStride * $lookArea.Height)
    $lookBitmap.CopyPixels($lookArea, $lookPixels, $lookStride, 0)
    $script:HasLookDirections = $false
    for ($index = 3; $index -lt $lookPixels.Length; $index += 4) {
        if ($lookPixels[$index] -ne 0) { $script:HasLookDirections = $true; break }
    }

    $script:Frames = @{}
    for ($row = 0; $row -lt 11; $row++) {
        for ($column = 0; $column -lt 8; $column++) {
            $rect = New-Object System.Windows.Int32Rect(($column * $script:CellWidth), ($row * $script:CellHeight), $script:CellWidth, $script:CellHeight)
            $frame = New-Object System.Windows.Media.Imaging.CroppedBitmap($bitmap, $rect)
            $frame.Freeze()
            $script:Frames["$row,$column"] = $frame
        }
    }

    $script:Animations = @{
        idle = @{ Row = 0; Frames = @(0, 1, 2, 3, 4, 5); Durations = @(280, 110, 110, 140, 140, 320) }
        right = @{ Row = 1; Frames = @(0, 1, 2, 3, 4, 5, 6, 7); Durations = @(120, 120, 120, 120, 120, 120, 120, 220) }
        left = @{ Row = 2; Frames = @(0, 1, 2, 3, 4, 5, 6, 7); Durations = @(120, 120, 120, 120, 120, 120, 120, 220) }
        wave = @{ Row = 3; Frames = @(0, 1, 2, 3); Durations = @(140, 140, 140, 280) }
        jump = @{ Row = 4; Frames = @(0, 1, 2, 3, 4); Durations = @(140, 140, 140, 140, 280) }
        failed = @{ Row = 5; Frames = @(0, 1, 2, 3, 4, 5, 6, 7); Durations = @(140, 140, 140, 140, 140, 140, 140, 240) }
        waiting = @{ Row = 6; Frames = @(0, 1, 2, 3, 4, 5); Durations = @(150, 150, 150, 150, 150, 260) }
        thinking = @{ Row = 7; Frames = @(0, 1, 2, 3, 4, 5); Durations = @(120, 120, 120, 120, 120, 220) }
        review = @{ Row = 8; Frames = @(0, 1, 2, 3, 4, 5); Durations = @(150, 150, 150, 150, 150, 280) }
    }

    $script:CurrentAnimation = 'idle'
    $script:FrameIndex = 0
    $script:AnimationLoopsRemaining = -1
    $script:NextFrameAt = [DateTime]::UtcNow
    $script:ModeDeadline = [DateTime]::UtcNow
    $script:LastTickAt = [DateTime]::UtcNow
    $script:WalkingEnabled = [bool]$config.startWalking
    $script:WalkDirection = -1
    $script:Dragging = $false
    $script:DragLastLeft = 0.0
    $script:ClickThrough = $false
    $script:WindowHandle = [IntPtr]::Zero
    $script:JumpBaseTop = 0.0
    $script:Random = New-Object System.Random

    function Get-RandomDuration {
        param([double]$MinimumSeconds, [double]$MaximumSeconds)
        $range = [Math]::Max(0.1, $MaximumSeconds - $MinimumSeconds)
        return $MinimumSeconds + ($script:Random.NextDouble() * $range)
    }

    function Set-FrameSource {
        param([int]$Row, [int]$Column)
        $petImage.Source = $script:Frames["$Row,$Column"]
    }

    function Set-PetAnimation {
        param([string]$Name, [int]$Loops = -1)
        $script:CurrentAnimation = $Name
        $script:FrameIndex = 0
        $script:AnimationLoopsRemaining = $Loops
        $animation = $script:Animations[$Name]
        Set-FrameSource -Row $animation.Row -Column $animation.Frames[0]
        $script:NextFrameAt = [DateTime]::UtcNow.AddMilliseconds($animation.Durations[0])
        if ($Name -eq 'jump') { $script:JumpBaseTop = $window.Top }
    }

    function Start-IdleMode {
        Set-PetAnimation -Name 'idle' -Loops -1
        $seconds = Get-RandomDuration -MinimumSeconds ([double]$config.idleMinSeconds) -MaximumSeconds ([double]$config.idleMaxSeconds)
        $script:ModeDeadline = [DateTime]::UtcNow.AddSeconds($seconds)
    }

    function Start-WalkMode {
        if (-not $script:WalkingEnabled) { Start-IdleMode; return }
        $name = if ($script:WalkDirection -gt 0) { 'right' } else { 'left' }
        Set-PetAnimation -Name $name -Loops -1
        $seconds = Get-RandomDuration -MinimumSeconds ([double]$config.walkMinSeconds) -MaximumSeconds ([double]$config.walkMaxSeconds)
        $script:ModeDeadline = [DateTime]::UtcNow.AddSeconds($seconds)
    }

    function Start-PetAction {
        param([string]$Name, [int]$Loops = 1)
        Set-PetAnimation -Name $Name -Loops $Loops
        $script:ModeDeadline = [DateTime]::MaxValue
    }

    function Set-ClickThrough {
        param([bool]$Enabled)
        $script:ClickThrough = $Enabled
        if ($script:WindowHandle -eq [IntPtr]::Zero) { return }
        $style = [PetNativeMethods]::GetWindowLong($script:WindowHandle, [PetNativeMethods]::GWL_EXSTYLE)
        if ($Enabled) { $style = $style -bor [PetNativeMethods]::WS_EX_TRANSPARENT }
        else { $style = $style -band (-bnot [PetNativeMethods]::WS_EX_TRANSPARENT) }
        [void][PetNativeMethods]::SetWindowLong($script:WindowHandle, [PetNativeMethods]::GWL_EXSTYLE, $style)
    }

    function Set-PetScale {
        param([double]$NewScale)
        $centerX = $window.Left + ($window.Width / 2.0)
        $bottom = $window.Top + $window.Height
        $script:Scale = $NewScale
        $window.Width = $script:CellWidth * $script:Scale
        $window.Height = $script:CellHeight * $script:Scale
        $window.Left = $centerX - ($window.Width / 2.0)
        $window.Top = $bottom - $window.Height
        Update-TraySizeChecks
    }

    function Update-TraySizeChecks {
        if ($null -eq $script:TraySizeItems) { return }
        foreach ($item in $script:TraySizeItems) {
            $percent = 0
            if ([int]::TryParse($item.Text.TrimEnd('%'), [ref]$percent)) {
                $item.Checked = [Math]::Abs($script:Scale - ([double]$percent / 100.0)) -lt 0.001
            }
        }
    }

    function Reset-PetPosition {
        $workArea = [System.Windows.SystemParameters]::WorkArea
        $window.Left = $workArea.Right - $window.Width - 20
        $window.Top = $workArea.Bottom - $window.Height - 8
    }

    function New-WpfMenuItem {
        param([string]$Header, [bool]$Checkable = $false, [bool]$Checked = $false)
        $item = New-Object System.Windows.Controls.MenuItem
        $item.Header = $Header
        $item.IsCheckable = $Checkable
        $item.IsChecked = $Checked
        return $item
    }

    $contextMenu = New-Object System.Windows.Controls.ContextMenu
    $waveItem = New-WpfMenuItem -Header $locale.menu.wave
    $jumpItem = New-WpfMenuItem -Header $locale.menu.jump
    $thinkItem = New-WpfMenuItem -Header $locale.menu.think
    $waitItem = New-WpfMenuItem -Header $locale.menu.wait
    $oopsItem = New-WpfMenuItem -Header $locale.menu.oops
    $reviewItem = New-WpfMenuItem -Header $locale.menu.review

    foreach ($item in @($waveItem, $jumpItem, $thinkItem, $waitItem, $oopsItem, $reviewItem)) {
        [void]$contextMenu.Items.Add($item)
    }
    $window.ContextMenu = $contextMenu

    $waveItem.Add_Click({ Start-PetAction -Name 'wave' -Loops 2 })
    $jumpItem.Add_Click({ Start-PetAction -Name 'jump' -Loops 1 })
    $thinkItem.Add_Click({ Start-PetAction -Name 'thinking' -Loops 3 })
    $waitItem.Add_Click({ Start-PetAction -Name 'waiting' -Loops 2 })
    $oopsItem.Add_Click({ Start-PetAction -Name 'failed' -Loops 1 })
    $reviewItem.Add_Click({ Start-PetAction -Name 'review' -Loops 2 })

    $window.Add_SourceInitialized({
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($window)
        $script:WindowHandle = $helper.Handle
    })

    $window.Add_MouseLeftButtonDown({
        param($sender, $eventArgs)
        if ($eventArgs.ClickCount -ge 2) { Start-PetAction -Name 'jump' -Loops 1; return }
        $script:Dragging = $true
        $script:DragLastLeft = $window.Left
        try { $window.DragMove() }
        finally {
            $script:Dragging = $false
            if (-not $script:WalkingEnabled) { Start-IdleMode }
            else { $script:ModeDeadline = [DateTime]::UtcNow.AddSeconds(4) }
        }
    })
    $window.Add_MouseRightButtonUp({ $contextMenu.IsOpen = $true })

    $script:NotifyIcon = New-Object System.Windows.Forms.NotifyIcon
    $script:NotifyIcon.Text = if ($appName.Length -gt 63) { $appName.Substring(0, 63) } else { $appName }
    $script:NotifyIcon.Icon = [System.Drawing.SystemIcons]::Application
    $script:NotifyIcon.Visible = $true

    $trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
    $trayShow = $trayMenu.Items.Add([string]$locale.menu.showHide)
    [void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $trayWalk = $trayMenu.Items.Add([string]$locale.menu.automaticWalking)
    $trayWalk.CheckOnClick = $true
    $trayWalk.Checked = $script:WalkingEnabled
    $trayTop = $trayMenu.Items.Add([string]$locale.menu.alwaysOnTop)
    $trayTop.CheckOnClick = $true
    $trayTop.Checked = $window.Topmost
    $trayClickThrough = $trayMenu.Items.Add([string]$locale.menu.clickThrough)
    $trayClickThrough.CheckOnClick = $true
    [void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $traySizeMenu = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList ([string]$locale.menu.size)
    $script:TraySizeItems = @()
    for ($percent = 10; $percent -le 100; $percent += 10) {
        $traySizeItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList ("$percent%")
        $traySizeItem.CheckOnClick = $true
        $scaleValue = [double]$percent / 100.0
        $traySizeItem.Add_Click({ Set-PetScale -NewScale $scaleValue }.GetNewClosure())
        [void]$traySizeMenu.DropDownItems.Add($traySizeItem)
        $script:TraySizeItems += $traySizeItem
    }
    [void]$trayMenu.Items.Add($traySizeMenu)
    $trayReset = $trayMenu.Items.Add([string]$locale.menu.resetPosition)
    [void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $trayExit = $trayMenu.Items.Add([string]$locale.menu.exit)
    $script:NotifyIcon.ContextMenuStrip = $trayMenu
    Update-TraySizeChecks

    $trayShow.Add_Click({ if ($window.IsVisible) { $window.Hide() } else { $window.Show() } })
    $script:NotifyIcon.Add_DoubleClick({ if ($window.IsVisible) { $window.Hide() } else { $window.Show() } })
    $trayWalk.Add_Click({
        $script:WalkingEnabled = $trayWalk.Checked
        if (-not $script:WalkingEnabled) { Start-IdleMode }
    })
    $trayTop.Add_Click({ $window.Topmost = $trayTop.Checked })
    $trayClickThrough.Add_Click({
        Set-ClickThrough -Enabled $trayClickThrough.Checked
    })
    $trayReset.Add_Click({ Reset-PetPosition })
    $trayExit.Add_Click({ $window.Close() })

    $script:Timer = New-Object System.Windows.Threading.DispatcherTimer
    $script:Timer.Interval = [TimeSpan]::FromMilliseconds(20)
    $script:Timer.Add_Tick({
        $now = [DateTime]::UtcNow
        $elapsed = [Math]::Min(0.1, ($now - $script:LastTickAt).TotalSeconds)
        $script:LastTickAt = $now

        if ($now -ge $script:NextFrameAt) {
            $animation = $script:Animations[$script:CurrentAnimation]
            $script:FrameIndex++
            if ($script:FrameIndex -ge $animation.Frames.Count) {
                if ($script:AnimationLoopsRemaining -eq -1) { $script:FrameIndex = 0 }
                elseif ($script:AnimationLoopsRemaining -gt 1) { $script:AnimationLoopsRemaining--; $script:FrameIndex = 0 }
                else {
                    if ($script:CurrentAnimation -eq 'jump') { $window.Top = $script:JumpBaseTop }
                    Start-IdleMode
                    $animation = $script:Animations[$script:CurrentAnimation]
                }
            }
            if ($script:CurrentAnimation -eq 'jump') {
                $jumpOffsets = @(0, -18, -42, -18, 0)
                $window.Top = $script:JumpBaseTop + ($jumpOffsets[$script:FrameIndex] * $script:Scale)
            }
            $animation = $script:Animations[$script:CurrentAnimation]
            Set-FrameSource -Row $animation.Row -Column $animation.Frames[$script:FrameIndex]
            $script:NextFrameAt = $now.AddMilliseconds($animation.Durations[$script:FrameIndex])
        }

        if ($script:Dragging) {
            $dragDelta = $window.Left - $script:DragLastLeft
            if ([Math]::Abs($dragDelta) -ge 0.5) {
                if ($dragDelta -gt 0) { $script:WalkDirection = 1 } else { $script:WalkDirection = -1 }
                $dragAnimation = if ($script:WalkDirection -gt 0) { 'right' } else { 'left' }
                if ($script:CurrentAnimation -ne $dragAnimation) { Set-PetAnimation -Name $dragAnimation -Loops -1 }
            }
            $script:DragLastLeft = $window.Left
        }
        elseif ($script:WalkingEnabled -and ($script:CurrentAnimation -eq 'right' -or $script:CurrentAnimation -eq 'left')) {
            $workArea = [System.Windows.SystemParameters]::WorkArea
            $window.Left += $script:WalkDirection * ([double]$config.walkSpeed) * $elapsed
            if ($window.Left -le $workArea.Left) {
                $window.Left = $workArea.Left
                $script:WalkDirection = 1
                Set-PetAnimation -Name 'right' -Loops -1
            }
            elseif (($window.Left + $window.Width) -ge $workArea.Right) {
                $window.Left = $workArea.Right - $window.Width
                $script:WalkDirection = -1
                Set-PetAnimation -Name 'left' -Loops -1
            }
        }

        if (-not $script:Dragging -and $now -ge $script:ModeDeadline) {
            if ($script:CurrentAnimation -eq 'idle' -and $script:WalkingEnabled) { Start-WalkMode }
            elseif ($script:CurrentAnimation -eq 'left' -or $script:CurrentAnimation -eq 'right') { Start-IdleMode }
        }

        if ($script:HasLookDirections -and $script:CurrentAnimation -eq 'idle' -and -not $contextMenu.IsOpen) {
            $mouse = [System.Windows.Forms.Control]::MousePosition
            $local = $window.PointFromScreen([System.Windows.Point]::new($mouse.X, $mouse.Y))
            $dx = $local.X - ($window.Width / 2.0)
            $dy = $local.Y - ($window.Height / 2.0)
            $distance = [Math]::Sqrt(($dx * $dx) + ($dy * $dy))
            if ($distance -le ([double]$config.cursorLookRadius)) {
                $angle = [Math]::Atan2($dx, -$dy) * 180.0 / [Math]::PI
                if ($angle -lt 0) { $angle += 360.0 }
                $lookIndex = [int]([Math]::Round($angle / 22.5)) % 16
                $lookRow = if ($lookIndex -lt 8) { 9 } else { 10 }
                Set-FrameSource -Row $lookRow -Column ($lookIndex % 8)
            }
        }
    })

    $window.Add_Closed({
        if ($null -ne $script:Timer) { $script:Timer.Stop() }
        if ($null -ne $script:NotifyIcon) { $script:NotifyIcon.Visible = $false; $script:NotifyIcon.Dispose() }
    })

    Reset-PetPosition
    Start-IdleMode
    $script:Timer.Start()

    if ($SelfTest) {
        $window.Opacity = 0
        $script:SelfTestTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:SelfTestTimer.Interval = [TimeSpan]::FromSeconds(1)
        $script:SelfTestTimer.Add_Tick({
            $script:SelfTestTimer.Stop()
            $window.Close()
        })
        $script:SelfTestTimer.Start()
    }

    $application = New-Object System.Windows.Application
    $application.ShutdownMode = [System.Windows.ShutdownMode]::OnMainWindowClose
    [void]$application.Run($window)

    if ($SelfTest) { Write-Output 'SELFTEST_OK' }
}
catch {
    if ($SelfTest) {
        Write-Error $_
        exit 1
    }
    try {
        Add-Type -AssemblyName PresentationFramework -ErrorAction SilentlyContinue
        [void][System.Windows.MessageBox]::Show($_.Exception.Message, [string]$locale.errorTitle, [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
    } catch {}
}
finally {
    if ($createdNew) { try { $mutex.ReleaseMutex() } catch {} }
    $mutex.Dispose()
}

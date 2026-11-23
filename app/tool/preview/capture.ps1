# Screenshots the design preview window without stealing focus:
# launches the built exe, resizes the window to phone proportions and captures
# it with PrintWindow (works even if another window is in front).
#
#   powershell -ExecutionPolicy Bypass -File tool\preview\capture.ps1 `
#       -Screen home -Theme dark -Out tool\preview\out\home-dark.png
param(
    [string]$Screen = "home",
    [string]$Theme = "dark",
    [string]$Shell = "mobile",
    [string]$Palette = "indigo",
    [string]$OpenPalette = "0",
    [int]$Width = 400,
    [int]$Height = 900,
    # Crop the magenta-ringed phone frame out of the window (mobile preview).
    [switch]$Phone,
    [Parameter(Mandatory = $true)][string]$Out
)

$ErrorActionPreference = "Stop"

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hh, bool repaint);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr hdc);
    [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleBitmap(IntPtr hdc, int w, int h);
    [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr hdc, IntPtr obj);
    [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr o);
    [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr hdc);
}
"@

Add-Type -AssemblyName System.Drawing

# The preview paints a magenta ring around the phone viewport; crop to the
# bounding box of everything that is not magenta.
function Get-PhoneFrame([System.Drawing.Image]$src) {
    $w = $src.Width; $h = $src.Height
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.DrawImage($src, 0, 0, $w, $h)
    $g.Dispose()
    $data = $bmp.LockBits(
        (New-Object System.Drawing.Rectangle 0, 0, $w, $h),
        [System.Drawing.Imaging.ImageLockMode]::ReadOnly,
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $bytes = New-Object byte[] ($data.Stride * $h)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $bmp.UnlockBits($data)
    $bmp.Dispose()

    $minX = $w; $minY = $h; $maxX = -1; $maxY = -1
    for ($y = 0; $y -lt $h; $y++) {
        $row = $y * $data.Stride
        for ($x = 0; $x -lt $w; $x++) {
            $i = $row + $x * 4
            $isMarker = ($bytes[$i] -eq 255) -and ($bytes[$i + 1] -eq 0) -and ($bytes[$i + 2] -eq 255)
            if ($isMarker) { continue }
            if ($x -lt $minX) { $minX = $x }
            if ($x -gt $maxX) { $maxX = $x }
            if ($y -lt $minY) { $minY = $y }
            if ($y -gt $maxY) { $maxY = $y }
        }
    }
    if ($maxX -lt 0) { return $src }
    $cropW = $maxX - $minX + 1
    $cropH = $maxY - $minY + 1
    $crop = New-Object System.Drawing.Bitmap $cropW, $cropH
    $cg = [System.Drawing.Graphics]::FromImage($crop)
    $cg.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, $cropW, $cropH),
        (New-Object System.Drawing.Rectangle $minX, $minY, $cropW, $cropH),
        [System.Drawing.GraphicsUnit]::Pixel)
    $cg.Dispose()
    Write-Host "cropped to ${cropW}x${cropH}"
    return $crop
}

$exe = Join-Path $PSScriptRoot "..\..\build\windows\x64\runner\Debug\thujia.exe"
if (-not (Test-Path $exe)) { throw "Build the preview first: flutter build windows --debug -t tool/preview/main.dart" }

$env:PREVIEW_SCREEN = $Screen
$env:PREVIEW_THEME = $Theme
$env:PREVIEW_SHELL = $Shell
$env:PREVIEW_PALETTE = $Palette
$env:PREVIEW_OPEN_PALETTE = $OpenPalette

$proc = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -PassThru
try {
    $handle = [IntPtr]::Zero
    for ($i = 0; $i -lt 120; $i++) {
        Start-Sleep -Milliseconds 200
        $proc.Refresh()
        if ($proc.HasExited) { throw "preview exited early (code $($proc.ExitCode))" }
        if ($proc.MainWindowHandle -ne [IntPtr]::Zero) { $handle = $proc.MainWindowHandle; break }
    }
    if ($handle -eq [IntPtr]::Zero) { throw "no window appeared" }

    # The runner clamps the window to its own minimum, which is fine.
    [void][Win]::ShowWindow($handle, 9)      # SW_RESTORE
    [void][Win]::MoveWindow($handle, 40, 20, $Width, $Height, $true)
    Start-Sleep -Milliseconds 1800           # first frame + fonts

    $rect = New-Object Win+RECT
    [void][Win]::GetWindowRect($handle, [ref]$rect)
    $w = $rect.Right - $rect.Left
    $h = $rect.Bottom - $rect.Top
    if ($w -le 0 -or $h -le 0) { throw "empty window rect" }

    $screenDc = [System.Drawing.Graphics]::FromImage(
        (New-Object System.Drawing.Bitmap 1, 1)).GetHdc()
    $memDc = [Win]::CreateCompatibleDC($screenDc)
    $hBmp = [Win]::CreateCompatibleBitmap($screenDc, $w, $h)
    [void][Win]::SelectObject($memDc, $hBmp)
    # 2 = PW_RENDERFULLCONTENT, required for GPU-composited (Flutter) windows.
    $ok = [Win]::PrintWindow($handle, $memDc, 2)

    $image = [System.Drawing.Image]::FromHbitmap($hBmp)
    if ($Phone) { $image = Get-PhoneFrame $image }
    $dir = Split-Path -Parent $Out
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $image.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)

    $image.Dispose()
    [void][Win]::DeleteObject($hBmp)
    [void][Win]::DeleteDC($memDc)
    Write-Output "saved $Out (${w}x${h}) printWindow=$ok"
}
finally {
    if (-not $proc.HasExited) { $proc.Kill() }
}

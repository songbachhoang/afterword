# Installs Afterword on a Kobo plugged into this PC. "Install Afterword.bat" starts it.
#
# It copies the afterword.koplugin folder that sits next to this file into KOReader's plugins
# folder on the Kobo, checks every file arrived intact, adds an Afterword entry to the Kobo's
# home-screen menu when NickelMenu is installed, keeps KOReader's files out of the Kobo
# library, and ejects the Kobo. Nothing else on the Kobo is touched.
#
# AFTERWORD_KOBO=<folder> skips finding and ejecting the Kobo and installs into that folder
# instead (for testing). Keep this file plain ASCII: Windows PowerShell 5.1 misreads UTF-8.
$ErrorActionPreference = 'Stop'
$plugin = Join-Path $PSScriptRoot 'afterword.koplugin'
$koreaderHelp = 'https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices'
# The same line docs/kobo-setup.md describes: Kobo's own library skips hidden folders.
$exclude = 'ExcludeSyncFolders=(\\.(?!kobo|adobe).+|([^.][^/]*/)+\\..+)'
# The same entry as device/nm/afterword: opens KOReader straight into Afterword.
$shortcut = "# NickelMenu entry: open KOReader straight into the Afterword hub.`n" +
    "menu_item :main :Afterword :cmd_spawn :quiet :exec env AFTERWORD_OPEN=1 /mnt/onboard/.adds/koreader/koreader.sh`n"
$arrow = [char]0x2192

function Stop-Install([string[]]$lines) { Write-Host ''; $lines | ForEach-Object { Write-Host $_ }; exit 1 }
function Join-Parts { [IO.Path]::Combine([string[]]$args) }

if (-not (Test-Path -LiteralPath (Join-Path $plugin 'main.lua'))) {
    Stop-Install @(
        "The afterword.koplugin folder isn't next to this file."
        'Unzip the whole Afterword-for-Kobo.zip first (right-click it, Extract All), then double-click'
        '"Install Afterword.bat" in the unzipped folder.'
    )
}

$kobo = $env:AFTERWORD_KOBO
while (-not $kobo) {
    $found = @([IO.DriveInfo]::GetDrives() | Where-Object {
        $_.IsReady -and ($_.VolumeLabel -eq 'KOBOeReader' -or (Test-Path -LiteralPath (Join-Path $_.Name '.kobo')))
    } | ForEach-Object { $_.Name })
    if ($found.Count -eq 1) {
        $kobo = $found[0]
    } elseif ($found.Count -gt 1) {
        Write-Host 'More than one Kobo is plugged in. Which one should get Afterword?'
        for ($i = 0; $i -lt $found.Count; $i++) { Write-Host "  $($i + 1)) $($found[$i])" }
        $n = Read-Host 'Type its number and press Enter'
        if ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le $found.Count) { $kobo = $found[[int]$n - 1] }
    } else {
        Write-Host 'No Kobo found. Plug the Kobo into this PC with its USB cable, then tap Connect on'
        Write-Host "the Kobo's screen. When KOBOeReader shows up in File Explorer, press Enter here to try again."
        [void](Read-Host)
    }
}
Write-Host "Installing Afterword on $kobo"

if (-not (Test-Path -LiteralPath (Join-Parts $kobo '.adds' 'koreader'))) {
    Stop-Install @(
        "KOReader isn't installed on this Kobo yet, and Afterword runs inside KOReader."
        "Install KOReader first, following $koreaderHelp"
        'then double-click "Install Afterword.bat" again.'
    )
}

# Copy into a side folder first, so the Afterword already on the Kobo stays usable until the
# new copy is proven complete. Only file contents are copied, never Windows' download marks.
$dest = Join-Parts $kobo '.adds' 'koreader' 'plugins'
$new = Join-Path $dest 'afterword.koplugin.new'
$files = @(Get-ChildItem -LiteralPath $plugin -Recurse -File -Force |
    Where-Object { $_.Name -ne '.DS_Store' -and -not $_.Name.StartsWith('._') })
function Target($file) { Join-Path $new $file.FullName.Substring($plugin.Length + 1) }
Write-Host 'Copying Afterword to the Kobo...'
try {
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
    foreach ($f in $files) {
        $target = Target $f
        [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target))
        [IO.File]::WriteAllBytes($target, [IO.File]::ReadAllBytes($f.FullName))
    }
} catch {
    Stop-Install @(
        'Copying stopped partway. Check the Kobo is still plugged in and has free space,'
        'then double-click "Install Afterword.bat" again.'
    )
}

# Copies to a Kobo can skip files without any error (docs/kobo-setup.md), so compare every file.
$bad = 0
foreach ($f in $files) {
    $target = Target $f
    if (-not (Test-Path -LiteralPath $target) -or
        (Get-FileHash -LiteralPath $f.FullName).Hash -ne (Get-FileHash -LiteralPath $target).Hash) {
        Write-Host "  Didn't copy correctly: $($f.FullName.Substring($plugin.Length + 1))"
        $bad++
    }
}
if ($bad -or @(Get-ChildItem -LiteralPath $new -Recurse -File -Force).Count -ne $files.Count) {
    Remove-Item -LiteralPath $new -Recurse -Force
    Stop-Install @(
        "Some files didn't copy correctly, so nothing was changed on the Kobo."
        'Unplug the Kobo, plug it back in, tap Connect, then double-click "Install Afterword.bat" again.'
    )
}

# Swap in the new copy. Removing the old folder first means files from an older version don't
# linger. Afterword was called Carta before v1.0.0; that old folder goes too.
try {
    foreach ($old in 'afterword.koplugin', 'carta.koplugin') {
        $path = Join-Path $dest $old
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }
    Rename-Item -LiteralPath $new -NewName 'afterword.koplugin'
} catch {
    Stop-Install "Couldn't finish replacing the old Afterword. Double-click ""Install Afterword.bat"" again."
}
Write-Host "All $($files.Count) files verified."

$nm = Join-Parts $kobo '.adds' 'nm'
if (Test-Path -LiteralPath $nm) {
    [IO.File]::WriteAllText((Join-Path $nm 'afterword'), $shortcut)
    Write-Host "Added Afterword to the Kobo's home-screen menu."
}

# Add the line under [FeatureSettings] (or add that section), leaving every other byte as it
# was. Latin-1 maps each byte to one character, so reading and writing changes nothing else.
$conf = Join-Parts $kobo '.kobo' 'Kobo' 'Kobo eReader.conf'
if (Test-Path -LiteralPath $conf) {
    $bytes = [Text.Encoding]::GetEncoding(28591)
    $text = $bytes.GetString([IO.File]::ReadAllBytes($conf))
    if ($text -notmatch '(?m)^ExcludeSyncFolders=') {
        $section = [regex]::Match($text, '(?m)^\[FeatureSettings\][^\n]*\n')
        if ($section.Success) {
            $text = $text.Insert($section.Index + $section.Length, "$exclude`n")
        } else {
            if ($text.Length -and -not $text.EndsWith("`n")) { $text += "`n" }
            $text += "`n[FeatureSettings]`n$exclude`n"
        }
        [IO.File]::WriteAllBytes($conf, $bytes.GetBytes($text))
        Write-Host "Told the Kobo library to skip KOReader's files."
    }
}

if (-not $env:AFTERWORD_KOBO) {
    try {
        (New-Object -ComObject Shell.Application).Namespace(17).ParseName($kobo.TrimEnd('\')).InvokeVerb('Eject')
        Start-Sleep -Seconds 3
    } catch {}
    if (Test-Path -LiteralPath $kobo) {
        Write-Host "Couldn't eject the Kobo by itself. In File Explorer, right-click KOBOeReader and"
        Write-Host 'choose Eject before you unplug it.'
    } else {
        Write-Host 'Ejected the Kobo.'
    }
}
Write-Host ''
Write-Host "Done. Unplug the Kobo, open KOReader, then Afterword (home screen menu, or Tools $arrow More tools $arrow Afterword)."

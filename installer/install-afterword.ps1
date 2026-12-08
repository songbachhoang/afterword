# Installs Afterword on a Kobo plugged into this PC. "Install Afterword.bat" starts it.
#
# What it does, in this order, stopping at the first problem:
# 1. If KOReader is missing, copies it from kobo-files\koreader (firmware 4.x only).
# 2. Copies the afterword.koplugin folder next to this file into KOReader's plugins folder.
# 3. If NickelMenu is missing, puts its KoboRoot.tgz in .kobo\ (firmware 4.x only); the Kobo
#    installs it after the eject. NickelMenu last, so its menu never points at a KOReader
#    that failed to copy.
# 4. Adds the KOReader and Afterword entries to the home-screen menu (More), keeps KOReader's
#    files out of the Kobo library, and ejects the Kobo.
# Every copy goes to a side folder first and is compared file by file before it's used.
# KOReader and NickelMenu are left alone when they're already there.
#
# AFTERWORD_KOBO=<folder> skips finding and ejecting the Kobo and installs into that folder
# instead (for testing). Keep this file plain ASCII: Windows PowerShell 5.1 misreads UTF-8.
$ErrorActionPreference = 'Stop'
$plugin = Join-Path $PSScriptRoot 'afterword.koplugin'
$files = Join-Path $PSScriptRoot 'kobo-files'
$koreaderHelp = 'https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices'
# The same line docs/kobo-setup.md describes: Kobo's own library skips hidden folders.
$exclude = 'ExcludeSyncFolders=(\\.(?!kobo|adobe).+|([^.][^/]*/)+\\..+)'
# The same entries as docs/kobo-setup.md and device/nm/afterword.
$koreaderEntry = "menu_item :main :KOReader :cmd_spawn :quiet :exec /mnt/onboard/.adds/koreader/koreader.sh`n"
$afterwordEntry = "# NickelMenu entry: open KOReader straight into the Afterword hub.`n" +
    "menu_item :main :Afterword :cmd_spawn :quiet :exec env AFTERWORD_OPEN=1 /mnt/onboard/.adds/koreader/koreader.sh`n"
$arrow = [char]0x2192
$again = 'double-click "Install Afterword.bat" again.'

function Stop-Install([string[]]$lines) { Write-Host ''; $lines | ForEach-Object { Write-Host $_ }; exit 1 }
function Join-Parts { [IO.Path]::Combine([string[]]$args) }
function Same-File($a, $b) {
    (Test-Path -LiteralPath $b) -and (Get-FileHash -LiteralPath $a).Hash -eq (Get-FileHash -LiteralPath $b).Hash
}
# Copy-Verified <folder> <new folder>: copies every file, then compares each one, because
# copies to a Kobo can skip files without any error (docs/kobo-setup.md). Returns how many
# files were copied, or 0 if any didn't copy. Only contents are copied, not download marks.
function Copy-Verified([string]$from, [string]$to) {
    $list = @(Get-ChildItem -LiteralPath $from -Recurse -File -Force |
        Where-Object { $_.Name -ne '.DS_Store' -and -not $_.Name.StartsWith('._') })
    try {
        if (Test-Path -LiteralPath $to) { Remove-Item -LiteralPath $to -Recurse -Force }
        foreach ($f in $list) {
            $target = Join-Path $to $f.FullName.Substring($from.Length + 1)
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
            [IO.File]::WriteAllBytes($target, [IO.File]::ReadAllBytes($f.FullName))
        }
    } catch { return 0 }
    $bad = 0
    foreach ($f in $list) {
        $rel = $f.FullName.Substring($from.Length + 1)
        if (-not (Same-File $f.FullName (Join-Path $to $rel))) { Write-Host "  Didn't copy correctly: $rel"; $bad++ }
    }
    if ($bad -or @(Get-ChildItem -LiteralPath $to -Recurse -File -Force).Count -ne $list.Count) { return 0 }
    return $list.Count
}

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

# KOReader and NickelMenu need Kobo firmware 4.x. Check once, before anything is changed.
$adds = Join-Path $kobo '.adds'
$needKoreader = -not (Test-Path -LiteralPath (Join-Path $adds 'koreader'))
$needNm = -not (Test-Path -LiteralPath (Join-Path $adds 'nm'))
if ($needKoreader -or $needNm) {
    if (-not (Test-Path -LiteralPath (Join-Path $files 'KoboRoot.tgz')) -or
        -not (Test-Path -LiteralPath (Join-Parts $files 'koreader' 'koreader.sh'))) {
        Stop-Install @(
            "The kobo-files folder isn't next to this file."
            'Unzip the whole Afterword-for-Kobo.zip first (right-click it, Extract All), then double-click'
            '"Install Afterword.bat" in the unzipped folder.'
        )
    }
    $firmware = ''
    $versionFile = Join-Parts $kobo '.kobo' 'version'
    if (Test-Path -LiteralPath $versionFile) {
        $firmware = "$(((Get-Content -LiteralPath $versionFile -TotalCount 1) -split ',')[2])".Trim()
    }
    if ($firmware -notlike '4.*') {
        if ($firmware) { $about = "This Kobo runs firmware $firmware." }
        else { $about = "Couldn't read which firmware this Kobo runs." }
        if ($needKoreader) {
            Stop-Install @(
                $about
                "Afterword opens from the Kobo's home screen through NickelMenu, which only works on"
                "Kobo firmware 4.x so far, so nothing was changed. KOReader's own guide covers other"
                "ways to set up this Kobo: $koreaderHelp"
                "Once KOReader is on the Kobo, $again"
            )
        }
        Write-Host "$about NickelMenu, the home-screen launcher, only works on firmware 4.x so far,"
        Write-Host 'so it was skipped. Open Afterword from KOReader instead.'
        $needNm = $false
    }
}

if ($needKoreader) {
    $koreader = Join-Path $files 'koreader'
    $version = Get-Content -LiteralPath (Join-Path $koreader 'git-rev') -TotalCount 1
    $all = @(Get-ChildItem -LiteralPath $koreader -Recurse -File -Force)
    $bytes = ($all | Measure-Object -Property Length -Sum).Sum
    $need = [math]::Floor($bytes / 1MB) + [math]::Floor($all.Count / 32) + 10  # plus up to 32 KB of slack per file
    $drive = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot((Resolve-Path -LiteralPath $kobo).ProviderPath))
    $free = [math]::Floor($drive.AvailableFreeSpace / 1MB)
    if ($free -lt $need) {
        Stop-Install @(
            "KOReader needs about $need MB free on the Kobo, but it only has $free MB."
            "Remove a few books from the Kobo to make room, then $again"
        )
    }
    Write-Host "Copying KOReader $version to the Kobo (about $($all.Count) files, this takes a minute)..."
    $new = Join-Path $adds 'koreader.new'
    $count = Copy-Verified $koreader $new
    if (-not $count) {
        if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
        Stop-Install @(
            "KOReader didn't copy correctly, so it wasn't installed and nothing else was changed."
            "Unplug the Kobo, plug it back in, tap Connect, then $again"
        )
    }
    try { Rename-Item -LiteralPath $new -NewName 'koreader' } catch { Stop-Install "Couldn't finish installing KOReader. $again" }
    Write-Host "Installed KOReader $version. All $count files verified."
}

# The Afterword already on the Kobo stays usable until the new copy is proven complete.
$dest = Join-Parts $adds 'koreader' 'plugins'
$new = Join-Path $dest 'afterword.koplugin.new'
Write-Host 'Copying Afterword to the Kobo...'
$count = Copy-Verified $plugin $new
if (-not $count) {
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
    Stop-Install @(
        "Some Afterword files didn't copy correctly, so Afterword wasn't changed."
        "Unplug the Kobo, plug it back in, tap Connect, then $again"
    )
}
# Removing the old folder first means files from an older version don't linger. Afterword was
# called Carta before v1.0.0; that old folder goes too.
try {
    foreach ($old in 'afterword.koplugin', 'carta.koplugin') {
        $path = Join-Path $dest $old
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }
    Rename-Item -LiteralPath $new -NewName 'afterword.koplugin'
} catch {
    Stop-Install "Couldn't finish replacing the old Afterword. $again"
}
Write-Host "All $count files verified."

$nmAdded = $false
$tgz = Join-Path $files 'KoboRoot.tgz'
$root = Join-Parts $kobo '.kobo' 'KoboRoot.tgz'
$nm = Join-Path $adds 'nm'
if ($needNm) {
    # A KoboRoot.tgz that's already there is a Kobo update waiting to install: don't replace it.
    if ((Test-Path -LiteralPath $root) -and -not (Same-File $tgz $root)) {
        Stop-Install @(
            'The Kobo has an update waiting to install.'
            "Unplug it, let it finish and restart, then plug it back in and $again"
        )
    }
    try { [IO.File]::WriteAllBytes($root, [IO.File]::ReadAllBytes($tgz)) } catch {}
    if (-not (Same-File $tgz $root)) {
        if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Force }
        Stop-Install "NickelMenu didn't copy correctly. Unplug the Kobo, plug it back in, tap Connect, then $again"
    }
    [void][IO.Directory]::CreateDirectory($nm)
    $nmAdded = $true
    Write-Host 'NickelMenu will install when you unplug: the Kobo restarts once by itself.'
}

# Run again before unplugging: NickelMenu is still waiting to install.
if ((Test-Path -LiteralPath $tgz) -and (Same-File $tgz $root)) { $nmAdded = $true }
$hasNm = Test-Path -LiteralPath $nm
if ($hasNm) {
    # Add a KOReader entry only if no other NickelMenu file already opens KOReader.
    $opens = @(Get-ChildItem -LiteralPath $nm -File -Force | Where-Object { $_.Name -ne 'afterword' } |
        Select-String -SimpleMatch 'koreader/koreader.sh' -List)
    if (-not $opens.Count) { [IO.File]::WriteAllText((Join-Path $nm 'koreader'), $koreaderEntry) }
    [IO.File]::WriteAllText((Join-Path $nm 'afterword'), $afterwordEntry)
    Write-Host "Added Afterword to the Kobo's home-screen menu (More)."
}

# Add the line under [FeatureSettings] (or add that section), leaving every other byte as it
# was. Latin-1 maps each byte to one character, so reading and writing changes nothing else.
$conf = Join-Parts $kobo '.kobo' 'Kobo' 'Kobo eReader.conf'
if (Test-Path -LiteralPath $conf) {
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    $text = $latin1.GetString([IO.File]::ReadAllBytes($conf))
    if ($text -notmatch '(?m)^ExcludeSyncFolders=') {
        $section = [regex]::Match($text, '(?m)^\[FeatureSettings\][^\n]*\n')
        if ($section.Success) {
            $text = $text.Insert($section.Index + $section.Length, "$exclude`n")
        } else {
            if ($text.Length -and -not $text.EndsWith("`n")) { $text += "`n" }
            $text += "`n[FeatureSettings]`n$exclude`n"
        }
        [IO.File]::WriteAllBytes($conf, $latin1.GetBytes($text))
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
if ($nmAdded) {
    Write-Host 'Done. Unplug the Kobo. It shows an update screen and restarts once (about a minute).'
    Write-Host 'Then tap More at the bottom right of the home screen and choose Afterword.'
    Write-Host "(Inside KOReader, it's also under Tools $arrow More tools $arrow Afterword.)"
} elseif ($hasNm) {
    Write-Host 'Done. Unplug the Kobo, tap More at the bottom right of the home screen, and choose Afterword.'
    Write-Host "(Inside KOReader, it's also under Tools $arrow More tools $arrow Afterword.)"
} else {
    Write-Host "Done. Unplug the Kobo, open KOReader, then Tools $arrow More tools $arrow Afterword."
}

# Copyright 2026 Han Li and contributors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Runs only on a disposable Windows Actions runner. Mount an existing volume
# at a fresh empty directory; never dismount, format or modify the volume.
param([string]$Vfox, [string]$Plugin, [string]$Work)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'This fixture is for a GitHub-hosted Windows runner only.'
}
# Go's temporary path may use an 8.3 name; vfox reports long paths.
$Work = [IO.Path]::GetFullPath($Work)
& $Vfox add --source $Plugin scala
if ($LASTEXITCODE -ne 0) { throw 'Could not install the test plugin' }

$mountvol = Join-Path $env:SystemRoot 'System32\mountvol.exe'
$drive = [IO.Path]::GetPathRoot($Work)
$volume = (& $mountvol $drive /L | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $volume -notmatch '^\\\\\?\\Volume\{[0-9a-f-]+\}\\$') {
    throw "No volume name for $drive"
}
# Keep the mount out of the recursive checkout and temp-directory cleanup paths.
$mount = Join-Path "$($env:SystemDrive)\" ('vfox-scala-mount-' + [guid]::NewGuid())
$external = Join-Path $Work 'external scala'
$direct = Join-Path $Work 'tools\scala'
$manager = Join-Path $Work 'profile\.local\share\mise\installs\scala'
foreach ($dir in $direct, $external) {
    $null = New-Item -ItemType Directory -Path "$dir\bin","$dir\lib"
    Set-Content -LiteralPath "$dir\bin\scala.bat" -Value '@exit /b 127' -Encoding Ascii
}
Set-Content -LiteralPath "$direct\VERSION" -Value 'version:=3.4.0' -Encoding Ascii
$null = New-Item -ItemType File -Path "$external\lib\scala-library.jar"
$null = New-Item -ItemType Directory -Path $manager
# Only the fully named relative symlink is in the scanned root. Its
# target is a junction outside the root, so neither hop can be skipped.
$junction = Join-Path (Split-Path $manager -Parent) 'external-junction'
$alias = Join-Path $manager '2.13.18'
$null = New-Item -ItemType Junction -Path $junction -Target $external
try {
    Push-Location -LiteralPath $manager
    try {
        # Windows PowerShell 5.1's New-Item can resolve Target to an absolute
        # path. Use a fixed mklink command to preserve the actual relative text.
        & "$env:SystemRoot\System32\cmd.exe" /D /C 'mklink /D 2.13.18 ..\external-junction'
        if ($LASTEXITCODE -ne 0) { throw 'Could not create relative directory symlink' }
    } finally {
        Pop-Location
    }
    $entry = Get-Item -LiteralPath $alias -Force
    $target = $entry.Target | Select-Object -First 1
    if ($entry.LinkType -ne 'SymbolicLink' -or !$target -or [IO.Path]::IsPathRooted($target)) {
        throw "Expected a directory symlink with a relative target, got '$target'"
    }
    $null = New-Item -ItemType Directory -Path $mount
    & $mountvol $mount $volume
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the temporary volume mount' }
    try {
        $mountedWork = Join-Path $mount $Work.Substring($drive.Length)
        $env:SCALA_HOME = Join-Path $mountedWork 'tools\scala'
        $env:USERPROFILE = Join-Path $mountedWork 'profile'
        $result = & $Vfox link --detect -y scala
        if ($LASTEXITCODE -ne 0) { throw "Detection failed: $result" }
        # vfox may emit ANSI SGR color codes even when its output is captured.
        $result = $result -replace ([char]27 + '\[[0-9;]*m'), ''
        # Preserve the mount; follow the relative directory symlink and then the junction.
        foreach ($expected in "Linked scala@3.4.0 -> $env:SCALA_HOME", "Linked scala@2.13.18 -> $external") {
            if ($result -notcontains $expected) { throw "Missing '$expected' in: $result" }
        }
    } finally {
        & $mountvol $mount /D
        if ($LASTEXITCODE -ne 0) { throw 'Could not detach the temporary mount point' }
    }
} finally {
    # Nonrecursive even if the mount or junction is still attached.
    foreach ($dir in $alias, $junction, $mount) {
        if ([IO.Directory]::Exists($dir)) { [IO.Directory]::Delete($dir) }
    }
}

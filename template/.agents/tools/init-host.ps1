# Runs on the Windows HOST before the container is created (devcontainer initializeCommand, working
# directory = project root): creates every bind-mount source below the user's home that
# .devcontainer/devcontainer.json names ("source=${localEnv:HOME}${localEnv:USERPROFILE}/..."), because a
# missing source stops the container start. Linux/macOS: init-host.sh.
# Why scripts: the devcontainer CLI hands initializeCommand to "cmd.exe /c" with every " escaped as \",
# which cmd keeps, so a quoted mkdir in the string fails ("syntax incorrect") on every Windows host.
$ErrorActionPreference = 'Stop'
$userHome = "$env:HOME$env:USERPROFILE"   # same concatenation as the mounts
$re = 'source=\$\{localEnv:HOME\}\$\{localEnv:USERPROFILE\}(/[^,"]*)'
foreach ($line in Get-Content -LiteralPath '.devcontainer/devcontainer.json') {
    if ($line -match '^\s*//') { continue }
    foreach ($m in [regex]::Matches($line, $re)) {
        $dir = $userHome + $m.Groups[1].Value
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
            [void][System.IO.Directory]::CreateDirectory($dir)
            Write-Output "init-host: created $dir"
        }
    }
}

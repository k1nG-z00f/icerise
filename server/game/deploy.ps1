# IceRise: build the Windows playtest, redeploy the SRV54 game servers and publish the zip.
#   powershell -File server\game\deploy.ps1 -Tag meshy              # everything
#   powershell -File server\game\deploy.ps1 -SkipPublish            # servers only
#   powershell -File server\game\deploy.ps1 -SkipServer -Tag fix    # client zip only
# Ship server and client together whenever collision, models or Net.PROTOCOL change.
# Needs `ssh srv54` (key auth) and sudo on SRV54. Never ships addons/GD-Sync/keys.cfg.
param(
  [string]$Tag = "build",
  [switch]$SkipServer,
  [switch]$SkipPublish
)
$ErrorActionPreference = "Stop"
$godot = "C:\Users\Mat\Downloads\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe"
$proj = Resolve-Path "$PSScriptRoot\..\.."
$builds = "D:\GodotProjects\IceRise_builds"
$tmp = Join-Path $env:TEMP "icerise_deploy"
New-Item -ItemType Directory -Force $tmp | Out-Null

function Invoke-Export([string]$Mode, [string]$Out) {
  $p = Start-Process $godot -ArgumentList '--headless', '--path', "`"$proj`"", $Mode, '"Windows Playtest"', "`"$Out`"" `
    -RedirectStandardOutput "$tmp\export.out" -RedirectStandardError "$tmp\export.err" -PassThru -NoNewWindow
  $p.WaitForExit(900000) | Out-Null
  $pck = [IO.Path]::ChangeExtension($Out, "pck")
  if (Select-String -Path $pck -Pattern 'GD-Sync/keys.cfg' -SimpleMatch -Quiet) { throw "keys.cfg found in $pck" }
  "{0} {1:N1} MB" -f $Mode, ((Get-Item $pck).Length / 1MB)
}

"protocol: " + (Select-String -Path "$proj\game\autoload\Net.gd" -Pattern 'const PROTOCOL').Line.Trim()

if (-not $SkipServer) {
  Push-Location $proj
  $tgz = "$tmp\icerise-project.tgz"
  tar -czf $tgz --exclude=addons/godotsteam --exclude=addons/.godot_ai_update --exclude=addons/GD-Sync/keys.cfg `
    --exclude=assets/meshy/meshy_output --exclude="*.dll" --exclude="*.dylib" --exclude="*.framework" `
    --exclude="*android*" --exclude="*.wasm" --exclude="__pycache__" `
    project.godot icon.svg icon.svg.import game assets demo entities addons Godot "Sound FX Starter Pack Vol. 1"
  Pop-Location
  if (tar -tzf $tgz | Select-String 'keys\.cfg') { throw "keys.cfg found in server tarball" }
  "server tarball {0:N1} MB" -f ((Get-Item $tgz).Length / 1MB)
  scp -q $tgz "$PSScriptRoot\icerise-setup.sh" "$PSScriptRoot\icerise-instance-setup.sh" srv54:/tmp/
  if (-not $?) { throw "upload failed" }
  ssh srv54 "sed -i 's/\r$//' /tmp/icerise-setup.sh /tmp/icerise-instance-setup.sh; sudo bash /tmp/icerise-setup.sh > /tmp/icerise-deploy.log 2>&1; tail -1 /tmp/icerise-deploy.log; sudo bash /tmp/icerise-instance-setup.sh enable | tail -1"
  Start-Sleep 50
  ssh srv54 "for u in icerise@7777 icerise-instance@7778 icerise-instance@7779 icerise-instance@7780 icerise-instance@7781; do echo == `$u `$(systemctl is-active `$u); sudo journalctl -u `$u --since '-3min' -o cat --no-pager | grep -E 'listening on UDP|SCRIPT ERROR|ERROR' | grep -v 'No active debugger' | tail -3; done"
}

if (-not $SkipPublish) {
  Get-ChildItem "$builds\windows", "$builds\windows_debug" -Exclude README.txt -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
  Invoke-Export '--export-release' "$builds\windows\IceRise.exe"
  Invoke-Export '--export-debug' "$builds\windows_debug\IceRise.exe"
  $name = "IceRise-playtest-{0}-{1}.zip" -f (Get-Date -Format yyyy-MM-dd), $Tag
  $zip = "$builds\$name"
  if (Test-Path $zip) { Remove-Item $zip }
  Compress-Archive -Path "$builds\windows" -DestinationPath $zip -CompressionLevel Optimal
  $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
  scp -q $zip srv54:/tmp/
  if (-not $?) { throw "upload failed" }
  ssh srv54 "icerise-publish-playtest /tmp/$name && rm -f /tmp/$name"
  $check = "$tmp\latest_check.zip"
  curl.exe -s -o $check https://mpayette.com/icerise/playtest/IceRise-playtest-latest.zip
  "published $name, download matches: " + ((Get-FileHash $check -Algorithm SHA256).Hash.ToLower() -eq $hash)
  Remove-Item $check
}

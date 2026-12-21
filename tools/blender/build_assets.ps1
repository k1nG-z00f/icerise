# Builds all models with Blender in the background and exports .glb files into assets/models.
# Usage:  .\tools\blender\build_assets.ps1                    (everything)
#         .\tools\blender\build_assets.ps1 -Only pistol,crate -SaveBlend
param([string[]]$Only = @(), [switch]$SaveBlend, [string]$Blender = "")

if (-not $Blender) {
	$cmd = Get-Command blender -ErrorAction SilentlyContinue
	if ($cmd) { $Blender = $cmd.Source }
}
if (-not $Blender) {
	$found = Get-ChildItem "C:\Program Files\Blender Foundation", "$env:LOCALAPPDATA\Programs", "C:\Program Files (x86)\Steam\steamapps\common\Blender", "D:\SteamLibrary\steamapps\common\Blender" `
		-Filter blender.exe -Recurse -Depth 2 -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
	if ($found) { $Blender = $found.FullName }
}
if (-not $Blender) { Write-Error "blender.exe not found. Pass -Blender 'C:\path\to\blender.exe'."; exit 1 }

$script = Join-Path $PSScriptRoot "build_all.py"
$extra = @()
if ($Only.Count -gt 0) { $extra += "--only", ($Only -join ",") }
if ($SaveBlend) { $extra += "--save-blend" }
Write-Host "Using $Blender"
& $Blender -b --factory-startup -P $script -- @extra
exit $LASTEXITCODE

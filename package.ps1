param(
    [string]$Client = (Join-Path $PSScriptRoot '..\..\hailstone-client'),
    [string]$Ref = 'upstream/main',
    [string]$Python = 'python'
)
$ErrorActionPreference = 'Stop'
$files = Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'scribe') -Recurse -Filter '*.lua' -File
foreach ($file in $files) {
    luac -p $file.FullName
    if ($LASTEXITCODE -ne 0) { throw "Invalid Lua source in $($file.Name)" }
}
$tool = git -C $Client show "${Ref}:tools/make_addon.py"
if ($LASTEXITCODE -ne 0 -or !$tool) { throw 'Cannot read the Hailstone packager' }
$dest = Join-Path $PSScriptRoot 'dist'
$tool | & $Python -B - --name scribe --kind script --version 0.1.1 --author fryguy503 `
    --caps read,ui,commands --required-tlos Me --suggested-tlos Merchant,Zone,Spell `
    --description 'Compare spells and disciplines across characters and plan scroll and tome purchases using observed prices.' `
    --dir (Join-Path $PSScriptRoot 'scribe') --out $dest
if ($LASTEXITCODE -ne 0) { throw 'Packaging failed' }
Get-Content -LiteralPath (Join-Path $dest 'hailstone-addon.txt')

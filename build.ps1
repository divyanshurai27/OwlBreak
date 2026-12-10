# Builds OwlBreak.exe with the C# compiler that ships with Windows (.NET Framework 4).
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$csc  = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$exe  = Join-Path $here 'OwlBreak.exe'
$ico  = Join-Path $here 'owl.ico'
$src  = (Get-ChildItem $here -Filter *.cs).FullName
# /codepage:65001 = source files are UTF-8 (needed for the Indian-language strings)
$opts = '/nologo', '/target:winexe', '/optimize+', '/codepage:65001', '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll'

# 1st pass without icon, use it to draw the icon, 2nd pass with icon
& $csc $opts "/out:$exe" $src
if ($LASTEXITCODE) { exit $LASTEXITCODE }
Start-Process -FilePath $exe -ArgumentList '--make-icon', "`"$ico`"" -Wait
& $csc $opts "/win32icon:$ico" "/out:$exe" $src
if ($LASTEXITCODE) { exit $LASTEXITCODE }
Write-Host "Built $exe"

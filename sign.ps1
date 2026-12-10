# Signs release files: writes <file>.sig next to each one.
# Usage:  sign.ps1                         (signs OwlBreak.exe next to this script)
#         sign.ps1 path\to\OwlBreak-mac.zip  (any other release file)
# Upload each file AND its .sig to the GitHub release. The apps install an update only if the signature matches.
param([string[]]$Files = @((Join-Path $PSScriptRoot 'OwlBreak.exe')))
$ErrorActionPreference = 'Stop'
$keyFile = Join-Path $env:USERPROFILE '.owlbreak\signing-key.xml'
if (-not (Test-Path $keyFile)) { throw "No signing key at $keyFile. Run newkey.ps1 once (or restore your backup)." }

$csp = New-Object Security.Cryptography.CspParameters 24
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider $csp
$rsa.PersistKeyInCsp = $false
$rsa.FromXmlString([IO.File]::ReadAllText($keyFile))
foreach ($f in $Files) {
    $full = (Resolve-Path $f).Path
    $sig  = $rsa.SignData([IO.File]::ReadAllBytes($full), 'SHA256')
    [IO.File]::WriteAllText("$full.sig", [Convert]::ToBase64String($sig))
    Write-Host "Signed: $full.sig"
}
$rsa.Dispose()

# Signs OwlBreak.exe for a release: writes OwlBreak.exe.sig next to it.
# Upload BOTH files to the GitHub release. The app installs an update only if the signature matches.
$ErrorActionPreference = 'Stop'
$keyFile = Join-Path $env:USERPROFILE '.owlbreak\signing-key.xml'
$exe     = Join-Path $PSScriptRoot 'OwlBreak.exe'
if (-not (Test-Path $keyFile)) { throw "No signing key at $keyFile. Run newkey.ps1 once (or restore your backup)." }

$csp = New-Object Security.Cryptography.CspParameters 24
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider $csp
$rsa.PersistKeyInCsp = $false
$rsa.FromXmlString([IO.File]::ReadAllText($keyFile))
$sig = $rsa.SignData([IO.File]::ReadAllBytes($exe), 'SHA256')
$rsa.Dispose()

[IO.File]::WriteAllText("$exe.sig", [Convert]::ToBase64String($sig))
Write-Host "Signed: $exe.sig"

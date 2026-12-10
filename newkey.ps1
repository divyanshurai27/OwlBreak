# One time only: creates the private signing key for OwlBreak updates and puts the public
# half into OwlBreak.cs. The private key stays OUTSIDE the repo. Back it up (pen drive /
# password manager): without it you can never ship an auto-update again.
$ErrorActionPreference = 'Stop'
$keyDir  = Join-Path $env:USERPROFILE '.owlbreak'
$keyFile = Join-Path $keyDir 'signing-key.xml'
$src     = Join-Path $PSScriptRoot 'OwlBreak.cs'

if (Test-Path $keyFile) { throw "A key already exists at $keyFile. Not overwriting it." }

$csp = New-Object Security.Cryptography.CspParameters 24
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider 3072, $csp
$rsa.PersistKeyInCsp = $false
New-Item -ItemType Directory -Force $keyDir | Out-Null
[IO.File]::WriteAllText($keyFile, $rsa.ToXmlString($true))      # private + public
$public = $rsa.ToXmlString($false)                               # public only
$rsa.Dispose()

$text = [IO.File]::ReadAllText($src)
$new  = $text -replace 'const string PublicKey = "[^"]*";', ('const string PublicKey = "' + $public + '";')
if ($new -eq $text) { throw "PublicKey line not found in OwlBreak.cs" }
[IO.File]::WriteAllText($src, $new, (New-Object Text.UTF8Encoding $false))

Write-Host "Private key: $keyFile  (KEEP SECRET, BACK IT UP)"
Write-Host "Public key written into OwlBreak.cs"

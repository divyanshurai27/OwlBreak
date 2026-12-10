# Shows how many times each OwlBreak release was downloaded from GitHub.
# Usage:  powershell -File downloads.ps1
$src  = Get-Content (Join-Path $PSScriptRoot 'OwlBreak.cs') -Raw
$repo = [regex]::Match($src, 'Repo = "([^"]+)"').Groups[1].Value
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$rels = Invoke-RestMethod "https://api.github.com/repos/$repo/releases" -Headers @{ 'User-Agent' = 'OwlBreak' }
$total = 0
foreach ($r in $rels) {
    $n = ($r.assets | Measure-Object download_count -Sum).Sum
    if ($n -eq $null) { $n = 0 }
    $total += $n
    "{0,-10} {1,6} downloads   ({2:yyyy-MM-dd})" -f $r.tag_name, $n, [datetime]$r.published_at
}
"-" * 40
"Total      {0,6} downloads" -f $total

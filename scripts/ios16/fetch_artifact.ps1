<#
conduit-ios16: download the newest .tipa (or build log) the
"TrollStore IPA (iOS 16)" workflow produced, from Windows, without gh.

Needs a GitHub token that can read the repository's Actions
(fine-grained: Actions read + Contents read; classic: repo). Put it in the
GITHUB_TOKEN environment variable for this PowerShell window only:

    $env:GITHUB_TOKEN = "<token>"
    .\scripts\ios16\fetch_artifact.ps1 -Repo <you>/conduit-ios16
    .\scripts\ios16\fetch_artifact.ps1 -Repo <you>/conduit-ios16 -Name build-log

Saves into .\build\artifacts\<run id>\ and unzips there.
See docs/fork/工具链.md.
#>
param(
    [Parameter(Mandatory = $true)][string]$Repo,
    [string]$Name = "Conduit-ios16-tipa",
    [string]$Branch = "ios16-trollstore",
    [string]$OutDir = "build\artifacts"
)

$ErrorActionPreference = "Stop"
if (-not $env:GITHUB_TOKEN) { throw "Set `$env:GITHUB_TOKEN first (see the header of this script)." }
$headers = @{
    Authorization          = "Bearer $($env:GITHUB_TOKEN)"
    Accept                 = "application/vnd.github+json"
    "X-GitHub-Api-Version" = "2022-11-28"
    "User-Agent"           = "conduit-ios16-fetch"
}

$runs = Invoke-RestMethod -Headers $headers -Uri "https://api.github.com/repos/$Repo/actions/workflows/trollstore-ipa.yml/runs?branch=$Branch&per_page=10"
$run = $runs.workflow_runs | Where-Object { $_.status -eq "completed" } | Select-Object -First 1
if (-not $run) { throw "No completed run of trollstore-ipa.yml on $Branch yet." }
Write-Host "Run $($run.id): $($run.conclusion), $($run.head_sha.Substring(0,7)), $($run.created_at)"

$arts = Invoke-RestMethod -Headers $headers -Uri "https://api.github.com/repos/$Repo/actions/runs/$($run.id)/artifacts"
$art = $arts.artifacts | Where-Object { $_.name -eq $Name } | Select-Object -First 1
if (-not $art) {
    $names = ($arts.artifacts | ForEach-Object { $_.name }) -join ", "
    throw "Run $($run.id) has no artifact '$Name' (it has: $names). A failed build only has build-log."
}

$dest = Join-Path $OutDir $run.id
New-Item -ItemType Directory -Force $dest | Out-Null
$zip = Join-Path $dest "$Name.zip"
Invoke-WebRequest -Headers $headers -Uri $art.archive_download_url -OutFile $zip
Expand-Archive -Force $zip $dest
Remove-Item $zip
Get-ChildItem $dest | Format-Table Name, Length
Write-Host "Saved to $dest"

param(
    [Parameter(Mandatory=$true)][string]$RunId,
    [string]$OutDir = "."
)

$ErrorActionPreference = "Stop"
$tokenPath = Join-Path $env:USERPROFILE ".workbuddy\pla\token"
if (-not (Test-Path $tokenPath)) { Write-Error "缺少 token 文件: $tokenPath"; exit 1 }
$tok = (Get-Content -Path $tokenPath -Raw).Trim()
$headers = @{ "User-Agent"="HF-fetch"; "Authorization"="Bearer $tok" }
$apiBase = "https://api.github.com/repos/Roxy99999/HalFiPad/actions/runs/$RunId"

$run = Invoke-RestMethod -Uri $apiBase -Headers $headers
if ($run.status -ne "completed" -or $run.conclusion -ne "success") {
    Write-Error "构建未成功: status=$($run.status) conclusion=$($run.conclusion)"
    exit 1
}
Write-Output "BUILD OK: $($run.html_url)"

$art = Invoke-RestMethod -Uri "$apiBase/artifacts" -Headers $headers
$a = $art.artifacts | Where-Object { $_.name -like "*rootless*" } | Select-Object -First 1
if (-not $a) { Write-Error "未找到 rootless artifact"; exit 1 }
Write-Output "ARTIFACT: $($a.name) id=$($a.id)"

$zipPath = Join-Path $OutDir "hf_artifact_$RunId.zip"
Invoke-WebRequest -Uri $a.archive_download_url -Headers $headers -OutFile $zipPath
Write-Output "DOWNLOADED: $zipPath ($((Get-Item $zipPath).Length) bytes)"

$extractDir = Join-Path $OutDir "hf_extract_$RunId"
if (Test-Path $extractDir) { Remove-Item -Recurse -Force $extractDir }
Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force

$deb = Get-ChildItem -Path $extractDir -Recurse -Filter "*.deb" | Select-Object -First 1
if (-not $deb) { Write-Error "zip 内未找到 deb"; exit 1 }
$finalPath = Join-Path $OutDir "HalFiPad_3.9.30_rootless.deb"
Copy-Item -Path $deb.FullName -Destination $finalPath -Force
Write-Output "DEB: $finalPath ($((Get-Item $finalPath).Length) bytes)"

Remove-Item -Force $zipPath
Remove-Item -Recurse -Force $extractDir

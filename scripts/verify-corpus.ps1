# verify-corpus.ps1 — L3 有规必有语料（执行版，不再只数目录）
#
# 旧版只统计 corpus/<id>/pass 与 /fail 下有没有文件，阈值默认 60%，于是"100% 覆盖"
# 的说法与门禁实际强度不符（文档写 80%，申报书写 100%）。现在覆盖率不再是统计量，
# 而是执行结果：每条规格的判据必须把 pass 侧判成合法、把 fail 侧判成违规，
# 缺一侧即红，判错一侧也即红。判据本身若被改成恒通过，fail 侧立刻变红。
#
# 用法: pwsh -File scripts/verify-corpus.ps1
# 退出码: 0 = 全部对照案例判对; 1 = 有缺例或判错

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$out = & moon run cmd -- verify-corpus 2>&1 | Out-String
$code = $LASTEXITCODE

$manifest = Get-Content 'specs\manifest.json' -Raw -Encoding UTF8 | ConvertFrom-Json
$expected = @($manifest).Count * 2
$okLines = @($out -split "`n" | Where-Object { $_ -match '^\s+OK\s' }).Count
$badLines = @($out -split "`n" | Where-Object { $_ -match 'MISMATCH|MISS |NO-RULES' })

Write-Host "[L3] 对照案例执行: $okLines/$expected 判对（pass 侧判合法 + fail 侧判违规）"
if ($badLines.Count -gt 0) {
  $badLines | Select-Object -First 20 | ForEach-Object { Write-Host "  - $($_.Trim())" }
}
if ($code -ne 0 -or $out -notmatch 'GATE: PASS' -or $okLines -lt $expected) {
  Write-Host "[L3] FAIL: 语料与判据不一致（exit=$code）" -ForegroundColor Red
  exit 1
}
Write-Host '[L3] OK: 每条规格都有合法/违规对照，且判据对两侧都判对'
exit 0

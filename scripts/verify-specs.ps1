# verify-specs.ps1 — R3 实现<->规格双向闭合（精确绑定版）
#
# 绑定不再靠"主题前缀 -> 类别"的人工映射表，也不再对 list-checks 输出做子串匹配
# （两者都会让门禁自己造自己的期望）。真正的绑定是运行期那一句：
#     gated_check("mcp.core.initialize", session, async fn() { check_initialize(session) })
# —— 每个检查在派发前必须点名它的规格，所以：
#   FWD: probe.mbt 中每个 gated_check 点名的 check_id 都必须有 spec.json，且规格可解析
#   REV: specs/manifest.json 登记的每个 check_id 都必须在 gated_check 派发点出现
#   DUP: 同一 check_id 在派发点出现次数记录并打印（自检/巡检两条流水线各一次）
# 另加内容指纹门禁（L4 非循环）：调用 CLI verify-specs 对规则内容实算指纹。
#
# 用法: pwsh -File scripts/verify-specs.ps1
# 退出码: 0 = 闭合且无漂移; 1 = 任一侧缺失

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$manifest = Get-Content 'specs\manifest.json' -Raw -Encoding UTF8 | ConvertFrom-Json
$specIds = @($manifest | ForEach-Object { $_.check_id })
Write-Host "[R3] manifest 登记检查项: $($specIds.Count)"

$probe = Join-Path $RepoRoot 'src\lib\probe.mbt'
if (-not (Test-Path $probe)) {
  Write-Host "[R3] FAIL: 找不到 src/lib/probe.mbt，无法验证绑定" -ForegroundColor Red
  exit 1
}
$text = Get-Content $probe -Raw -Encoding UTF8
$calls = @([regex]::Matches($text, 'gated_check\("([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
$called = @($calls | Sort-Object -Unique)
Write-Host "[R3] probe.mbt 派发点: $($calls.Count) 处 / $($called.Count) 个不同 check_id"

$failures = @()

# FWD：点名要得到规格，且规格必须带着可执行的判据
foreach ($id in $called) {
  $parts = $id -split '\.'
  if ($parts.Count -lt 3) { $failures += "[FWD] $id : check_id 形状不合法"; continue }
  $leaf = ($parts[2..($parts.Count - 1)]) -join '_'
  $specPath = Join-Path $RepoRoot ('specs\' + $parts[1] + '\' + $leaf + '\spec.json')
  if (-not (Test-Path $specPath)) { $failures += "[FWD] $id : 规格缺失 $specPath"; continue }
  $spec = Get-Content $specPath -Raw -Encoding UTF8 | ConvertFrom-Json
  if ($null -eq $spec.decision -or @($spec.decision.hard).Count -eq 0) {
    $failures += "[FWD] $id : decision.hard 为空，规格未表达判据"
  }
  if ($null -eq $spec.applies) {
    $failures += "[FWD] $id : 缺 applies，版本/能力/状态约束无从表达"
  }
  if ($null -eq $spec.norm -or [string]::IsNullOrEmpty($spec.norm.rule)) {
    $failures += "[FWD] $id : 缺 norm.rule，判据未写明规范依据"
  }
}

# REV：登记过的规格必须真被派发
foreach ($id in $specIds) {
  if ($called -notcontains $id) { $failures += "[REV] $id : 规格已登记但 probe.mbt 从不派发" }
}

if ($failures.Count -gt 0) {
  Write-Host "[R3] FAIL: $($failures.Count) 项绑定问题" -ForegroundColor Red
  $failures | ForEach-Object { Write-Host "  - $_" }
  exit 1
}
Write-Host "[R3] OK: 派发点与规格双向闭合（$($called.Count) 个 check_id 全覆盖，判据与约束齐备）"

# L4 非循环：指纹必须由规则内容实算得出（CLI 侧计算，PowerShell 只读退出码）
$out = & moon run cmd -- verify-specs 2>&1 | Out-String
$code = $LASTEXITCODE
if ($code -ne 0 -or $out -notmatch 'GATE: PASS') {
  Write-Host "[L4] FAIL: 规格内容指纹漂移（exit=$code）" -ForegroundColor Red
  Write-Host ($out -split "`n" | Select-Object -Last 20 | Out-String)
  exit 1
}
Write-Host '[L4] OK: 每条规格的内容实算指纹 == 存储指纹'
exit 0

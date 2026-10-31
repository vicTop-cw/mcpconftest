# 生成新检查项规格骨架（v0.10.0 三段式：norm / applies / decision）
# 用法: powershell -File scripts/new-check.ps1 -Id initialize -Category core -Title "initialize 握手检查"
#       [-Operations "initialize,notifications/initialized"] [-Capability logging]
#       [-MinRevision 2026-07-28] [-Phase post_initialize] [-Transport stdio]
param(
  [Parameter(Mandatory=$true)][string]$Id,
  [Parameter(Mandatory=$true)][string]$Category,
  [Parameter(Mandatory=$true)][string]$Title,
  [string]$Operations = "",
  [string]$Capability = "",
  [string]$MinRevision = "",
  [string]$Phase = "post_initialize",
  [string]$Transport = ""
)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

$checkId = "mcp.$Category.$Id"
$dir = "specs\$Category\$Id"
if (Test-Path "$dir\spec.json") {
  Write-Host "[new-check] REFUSE: $dir\spec.json already exists (不会覆写已封签规格)" -ForegroundColor Red
  exit 1
}
New-Item -ItemType Directory -Force -Path $dir | Out-Null

# 算子表见 src/lib/constraints.mbt check_assertion()：
#   present absent eq in nonempty min_len no_error has_error error_code
#   ref_eq all_items_have all_items_op implies deprecated_annotated
# decision.hard 留空 = 恒通过判据，会被语料门 G4 的 fail 侧判错打成红，因此这里放一条必然生效的占位。
$opList = @()
if ($Operations -ne "") { $opList = @($Operations -split ',' | ForEach-Object { $_.Trim() }) }

$spec = [ordered]@{
  check_id = $checkId
  category = $Category
  title    = $Title
  norm     = [ordered]@{
    operations         = $opList
    protocol_revisions = @("2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25", "2026-07-28")
    seps               = @()
    rule               = "TODO: 引用目标规范的 MUST/MUST NOT 原文（这是判据的真源，不是注释）"
  }
  applies  = [ordered]@{
    min_revision = $MinRevision
    capability   = $Capability
    phase        = $Phase
    transport    = $Transport
    backends     = @("js", "native")
  }
  decision = [ordered]@{
    hard = @(
      [ordered]@{ op = "eq"; path = "response.jsonrpc"; value = "2.0" },
      [ordered]@{ op = "no_error"; path = "" }
    )
    soft = @()
    skip_when = "TODO: 说明在什么前提下本项不可判定（必须落到 applies 门控或此处文字，不允许无原因 skip）"
  }
  # 指纹由 scripts/seal_spec_fingerprints.py 对规则内容实算后写入；手写值与实算值不等即 G3 红。
  fingerprint = ""
}

$spec | ConvertTo-Json -Depth 10 | Set-Content -Encoding UTF8 -NoNewline "$dir\spec.json"
@(
  "# $checkId",
  "",
  $Title,
  "",
  "规格真源：`spec.json`（L1），三段各自被执行：",
  "- `norm` 判定依据（operations / 协议修订 / SEP / 规则原文）",
  "- `applies` 版本·能力·会话阶段·传输·后端约束 ⇒ 引擎 `gate_applies()`，不满足则带原因 SKIP",
  "- `decision` HARD/SOFT 子句 ⇒ 引擎 `check_assertion()`，命中即点名违规",
  "",
  "## 合入前四件套",
  "",
  "1. `corpus/$checkId/pass/*.json` 与 `.../fail/*.json` 各至少 1 例（期望取自目录名）。",
  "2. `src/lib/probe.mbt` 派发点以 `gated_check(""$checkId"", session, ...)` 点名。",
  "3. `python scripts/seal_spec_fingerprints.py` 封签（L4：无指纹不发布）。",
  "4. `pwsh ./scripts/verify-iron-laws.ps1` 全绿（G3 指纹 / G4 对照 / G7 双向闭合）。"
) | Set-Content -Encoding UTF8 "$dir\README.md"

Write-Host "[new-check] created $dir\spec.json (fingerprint 待封签)"
Write-Host "[new-check] next: 补 norm.rule / decision 子句 -> 加 corpus\$checkId 的 pass+fail 语料 -> python scripts/seal_spec_fingerprints.py -> pwsh ./scripts/verify-iron-laws.ps1"

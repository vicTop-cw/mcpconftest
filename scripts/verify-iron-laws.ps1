# verify-iron-laws.ps1 — mcpconftest 铁律一键自检（全量门禁）
#
# 每一步都必须是「能失败」的门禁：只跑真实产物（moon check/test + CLI 子命令），
# 不 grep 自家文档标题（那属于自喂判据，改了 markdown 就变绿）。
#
# 用法: pwsh ./scripts/verify-iron-laws.ps1
# 退出码: 0 = 全部门禁通过; 1 = 任一门禁失败
#
# 门禁清单（与 docs/IRON-LAWS.md 的 R1-R8 一一对应）：
#   G1 双端静态检查          moon check js + native，0 错误
#   G2 双端单元测试          moon test  js + native，failed 必须为 0（判据核含成对违例对照）
#   G3 规格内容指纹无漂移    moon run cmd -- verify-specs（L4 非循环版：对规则内容实算）
#   G4 对照案例判别门        moon run cmd -- verify-corpus（合法侧判合法、违规侧判违规）
#   G5 fixture 快照一致 + R1 moon run cmd -- run --fixture，退出码 0（自检轴），再 diff 快照
#   G6 判定轴不可混淆        横幅必须分轴；歧义横幅 ALL GREEN 不得复现；空运行必须 3 不可判定
#   G7 实现<->规格双向闭合   scripts/verify-specs.ps1（R3）
#   G8 双端共识（L2）        同一批对照案例在 js 与 native 上判据结论逐字相同

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

$Results = [System.Collections.Generic.List[object]]::new()

function Record {
  param([string]$Name, [bool]$Ok, [string]$Detail = '')
  $status = if ($Ok) { 'PASS' } else { 'FAIL' }
  $Results.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
  Write-Host "[$status] $Name$(if ($Detail) { " :: $Detail" } else { '' })"
  if (-not $Ok) { Write-Host "  -> 门禁未通过" -ForegroundColor Red }
}

# Run a native command, capture combined output, and hand back (exitCode, text).
function Invoke-Native {
  param([string[]]$ArgsList)
  $out = & moon @ArgsList 2>&1 | Out-String
  return @{ Code = $LASTEXITCODE; Text = $out }
}

# ---- G1 双端静态检查 ----
foreach ($target in @('js', 'native')) {
  $r = Invoke-Native @('check', '--target', $target)
  $ok = ($r.Code -eq 0) -and ($r.Text -notmatch 'Error:')
  Record "G1 moon check ($target)" $ok ("exit=" + $r.Code)
}

# ---- G2 双端单元测试（含判据核的成对违例对照）----
foreach ($target in @('js', 'native')) {
  $r = Invoke-Native @('test', '--target', $target)
  $failed = 0
  if ($r.Text -match 'failed:\s*(\d+)') { $failed = [int]$Matches[1] }
  $note = ''
  # "测试判红"与"测试进程没跑完就崩"是两回事：本机/ windows runner 上 MoonBit native 测试
  # 可执行文件偶发 0xc0000374（堆损坏）崩溃，属工具链增量状态交互，不是本项目判据。
  # 只有崩溃形态且没有任何 failed 计数时才允许重试一次，且必须在回执里留下标记；failed>0 一律直接红。
  $crashed = ($r.Text -match 'Failed to run the test|0xc0000374|exited with exit code')
  if (($r.Code -ne 0) -and $crashed -and ($failed -eq 0)) {
    Write-Host "  [G2] $target 测试进程崩溃而非判红，重跑一次取证："
    ($r.Text -split "`n" | Select-String -Pattern 'Failed to run|exit code|Active test|\.mbt:\d+' | Select-Object -First 4) | ForEach-Object { Write-Host "    $_" }
    $r = Invoke-Native @('test', '--target', $target)
    if ($r.Text -match 'failed:\s*(\d+)') { $failed = [int]$Matches[1] }
    $note = ' [retried after toolchain crash]'
  }
  $ok = ($r.Code -eq 0) -and ($failed -eq 0)
  Record "G2 moon test ($target)" $ok ("exit=" + $r.Code + " failed=" + $failed + $note)
  if (-not $ok) {
    ($r.Text -split "`n" | Select-String -Pattern 'failed:|Error|Panic|\.mbt:\d+' | Select-Object -First 8) | ForEach-Object { Write-Host "    $_" }
  }
}

# ---- G3 规格内容指纹无漂移（L4 非循环）----
$r = Invoke-Native @('run', 'cmd', '--', 'verify-specs')
$ok = ($r.Code -eq 0) -and ($r.Text -match 'GATE: PASS')
Record 'G3 verify-specs 指纹对内容实算' $ok ("exit=" + $r.Code)
if (-not $ok) { Write-Host $r.Text }

# ---- G4 对照案例判别门 ----
$r = Invoke-Native @('run', 'cmd', '--', 'verify-corpus')
$ok = ($r.Code -eq 0) -and ($r.Text -match 'GATE: PASS')
Record 'G4 verify-corpus 合法/违规双侧判定' $ok ("exit=" + $r.Code)
if (-not $ok) { Write-Host ($r.Text -split "`n" | Select-Object -Last 30 | Out-String) }

# ---- G5 fixture 快照一致 + R1 skip_reason ----
$fxDir = Join-Path $env:TEMP ('mcpconftest-ironlaws-fx-' + [guid]::NewGuid().ToString('N'))
$r = Invoke-Native @('run', 'cmd', '--', 'run', '--fixture', '--report', $fxDir)
$fxCode = $r.Code
$repJson = Join-Path $fxDir 'report.json'
if (Test-Path $repJson) {
  & pwsh -File (Join-Path $PSScriptRoot 'verify-fixture.ps1') -ReportJson $repJson `
    -ExpectedJson (Join-Path $PSScriptRoot 'fixture-expected.json') | Out-Null
  $snapCode = $LASTEXITCODE
} else {
  $snapCode = 9
}
$ok = ($fxCode -eq 0) -and ($snapCode -eq 0)
Record 'G5 fixture 自检轴退出 0 且与快照一致' $ok ("cli exit=" + $fxCode + " snapshot exit=" + $snapCode)
if (Test-Path $fxDir) { Remove-Item $fxDir -Recurse -Force -ErrorAction SilentlyContinue }

# ---- G6 判定轴不可混淆 ----
$axisIssues = @()
# (a) 歧义横幅不得复现：一次运行里同时出现 ALL GREEN 与 fail 结论是本次驳回根因
if ($r.Text -match 'ALL GREEN') { $axisIssues += 'ambiguous banner ALL GREEN reappeared' }
if ($r.Text -notmatch 'AXIS2-CONFORMANCE') { $axisIssues += 'missing AXIS2-CONFORMANCE line' }
if ($r.Text -notmatch 'AXIS1-SELFTEST') { $axisIssues += 'missing AXIS1-SELFTEST line' }
if ($r.Text -notmatch 'GATE: (PASS|FAIL|INCONCLUSIVE)') { $axisIssues += 'missing GATE verdict line' }
# (b) 无法建立会话时不得报通过：空运行必须是不可判定（退出码 3）
$badDir = Join-Path $env:TEMP ('mcpconftest-ironlaws-bad-' + [guid]::NewGuid().ToString('N'))
$bad = Invoke-Native @('run', 'cmd', '--', 'run', '--server', 'mcpconftest-no-such-binary', '--report', $badDir)
if ($bad.Code -ne 3) { $axisIssues += "unreachable server exit=$($bad.Code), expected 3=INCONCLUSIVE" }
if ($bad.Text -match 'GATE: PASS') { $axisIssues += 'unreachable server judged GATE PASS' }
if ($bad.Text -notmatch 'GATE: INCONCLUSIVE') { $axisIssues += 'unreachable server did not report INCONCLUSIVE' }
if ($bad.Text -match 'NON-COMPLIANT') { $axisIssues += '会话未建立却被判成服务器不合规（探测侧失败被写成规范违规）' }
if (Test-Path $badDir) { Remove-Item $badDir -Recurse -Force -ErrorAction SilentlyContinue }
# (c) 源码面禁用歧义横幅：只扫 src/ 与 cmd/（门禁脚本自己写着这个字符串做断言，不在扫描面内）
$bannerHits = @(
  Get-ChildItem -Path (Join-Path $RepoRoot 'src'), (Join-Path $RepoRoot 'cmd') -Recurse -Include '*.mbt' -File |
    Select-String -Pattern 'ALL GREEN' -SimpleMatch |
    ForEach-Object { "$($_.Path.Substring($RepoRoot.Length + 1)):$($_.LineNumber)" }
)
if ($bannerHits.Count -gt 0) { $axisIssues += ("ambiguous banner still in source: " + ($bannerHits -join ', ')) }
Record 'G6 verdict axes separated + unreachable server yields exit 3' ($axisIssues.Count -eq 0) ($axisIssues -join '; ')

# ---- G7 实现<->规格双向闭合（R3）----
& pwsh -File (Join-Path $PSScriptRoot 'verify-specs.ps1') | Out-Null
$closureCode = $LASTEXITCODE
Record 'G7 verify-specs.ps1 双向闭合' ($closureCode -eq 0) ("exit=" + $closureCode)

# ---- G8 双端共识（L2）：同一批对照案例在 js 与 native 上判得一模一样 ----
$jsSum = & moon run --target js cmd -- verify-corpus 2>&1 | Out-String
$jsCode = $LASTEXITCODE
$natSum = & moon run --target native cmd -- verify-corpus 2>&1 | Out-String
$natCode = $LASTEXITCODE
$jsLine = ($jsSum -split "`n" | Where-Object { $_ -match 'mismatch=\d+ missing=\d+ rules=\d+' } | Select-Object -First 1)
$natLine = ($natSum -split "`n" | Where-Object { $_ -match 'mismatch=\d+ missing=\d+ rules=\d+' } | Select-Object -First 1)
$l2Ok = ($jsCode -eq 0) -and ($natCode -eq 0) -and ($jsLine) -and ($natLine) -and ($jsLine.Trim() -eq $natLine.Trim())
Record 'G8 L2 dual-backend consensus on corpus replay' $l2Ok ("js[$jsLine] native[$natLine]")

# ---- 汇总 ----
$failed = @($Results | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count -eq 0) {
  Write-Host "IRON LAWS: ALL PASS ($($Results.Count)/$($Results.Count) gates)" -ForegroundColor Green
  exit 0
} else {
  Write-Host "IRON LAWS: $($failed.Count) FAILED ($($Results.Count - $failed.Count)/$($Results.Count))" -ForegroundColor Red
  $failed | ForEach-Object { Write-Host "  - $($_.Name) :: $($_.Detail)" }
  exit 1
}

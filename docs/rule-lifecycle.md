# 规则演进流程（Rule Lifecycle）

> 新增/修改检查项必须走完整闭环，缺一步门禁即红。本页只写**当场真在跑的命令**；
> 判据本身见 `docs/IRON-LAWS.md`（R1–R8 + G1–G8 门禁表），冲突裁决台账见 `docs/criterion-conflicts.md`。

## 新增检查项

1. **写规格**：`pwsh -File scripts/new-check.ps1 -Id <name> -Category <category> -Title "<title>"`
   （可加 `-Operations` / `-Capability` / `-MinRevision` / `-Phase` / `-Transport`），
   生成 `specs/<category>/<name>/spec.json` + 同目录 `README.md`（**L1 规格即真源**）。
   三段各自被执行，缺一不可：
   - `norm`：operations / protocol_revisions / seps / rule（规则原文，判据的真源）
   - `applies`：min_revision / capability / phase / transport / backends
     ⇒ 引擎 `gate_applies()`，不满足 ⇒ 带原因 SKIP，不判 pass 也不判违规
   - `decision`：hard / soft 子句 + skip_when ⇒ 引擎 `check_assertion()`（14 个算子），
     hard 任一不满足即 HARD 违规
   - `fingerprint` **留空**：由第 4 步按内容实算写入（**L4 无指纹不发布**）；
     手写值与实算值不等，G3 直接判红
2. **加对照语料**：`corpus/<check_id>/pass/` 至少 1 例合法样例、`corpus/<check_id>/fail/`
   至少 1 例违规样例（**L3 有规必有语料**）。期望取自目录名，样例文件不携带期望判定，
   所以判据被改松时 fail 侧立刻变红——旧的"数目录 + 百分比阈值"做不到这件事。
3. **派发点名**：在 `src/lib/probe.mbt` 用 `gated_check("<check_id>", session, ...)` 挂载。
   只写 `src/lib/checks.mbt` 而不在派发点点名，规格就是死文档；G7（R3 双向闭合）会判红。
4. **封签**：`python scripts/seal_spec_fingerprints.py`
   （从 `moon run cmd -- verify-specs` 的实算值回填 `specs/**/spec.json` 与 `specs/manifest.json`，
   然后复跑门禁确认零漂移）。
5. **跑门禁**：`pwsh ./scripts/verify-iron-laws.ps1`（G1–G8，10 条）全绿，
   或 `bash scripts/ci.sh`；两者都已挂在 GitHub Actions 与 GitCode Actions 上。

## 修改既有检查项

- 仅改文案（`title`，或 `norm`/`applies`/`decision` 之外不影响判定的字段）：重跑第 4 步封签即可，
  指纹随内容变化自动反映。
- 改判据语义（`decision.hard|soft`、`applies.*`、`norm.rule`）：**破坏性变更** ⇒
  bump MINOR（`x.y.0` 递增，见 `docs/VERSIONING.md`）+ CHANGELOG "破坏性变更" 示警（**L5**）+
  显式提交 `scripts/fixture-expected.json` 快照变更（G5 实跑 diff 快照，数字对不上即红）。
- 判据与目标规范打架时：**目标规范优先于自研铁律**（R8）。先在
  `docs/criterion-conflicts.md` 入账（已修 Cn / 入账不修 Kn），再改判据；不为变绿而删案例、
  降 HARD 为 SOFT、加无原因 skip 或放宽门禁本身。
- 删除检查项：先在 CHANGELOG 示警，并保留一个版本周期的迁移说明；同步删规格与语料，
  否则 G7 REV 向（规格类别 → 实现主题）判红。

## 门禁速查

| 层 | 规则 | 当场真在跑的命令 |
|---|---|---|
| L1 规格即真源 | 每条规格三段齐且被引擎读取 | `moon run cmd -- explain-check <check_id>`（人工复核渲染出的三段）+ **G7** |
| L2 双端共识 | 同一批对照案例两后端读数逐字相同 | `pwsh ./scripts/verify-iron-laws.ps1` 的 **G8**（js / native 各跑 `verify-corpus` 并比对汇总） |
| L3 有规必有语料 | pass 侧判合法、fail 侧判违规并点名命中子句 | `moon run cmd -- verify-corpus`（当前 56 条逐条判对）+ **G4**，**无百分比阈值** |
| L4 无指纹不发布 | 存储指纹 == 内容实算指纹 | `moon run cmd -- verify-specs` + **G3**（重封：`python scripts/seal_spec_fingerprints.py`） |
| L5 破坏性变更示警 | 版本 bump + CHANGELOG + 快照 diff | **G5**（`run --fixture` 退出码 0 + `scripts/verify-fixture.ps1` 对 `scripts/fixture-expected.json` diff） |

> 历史上这里写过的 "L2 双端结果 diff（scripts/ci.sh）" 与 "L3 覆盖率 ≥ 60%、发布前 ≥ 80%"
> 都没有实现对应（前者从未被脚本执行，后者三处数字互相矛盾且用例从未跑），
> v0.10.0 起以本表的 G3/G4/G8 为准。

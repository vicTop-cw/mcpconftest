///|
/// mcpconftest CLI entry.
///
/// Two verdicts are reported and they are never merged into one word:
///   轴1 SELFTEST   — did the probe detect what its snapshot expects?
///                     (only meaningful with --fixture)
///   轴2 CONFORMANCE— is the probed server compliant with the spec?
/// Exit codes (documented, asserted by scripts/verify-iron-laws.ps1):
///   0 GATE PASS   1 GATE FAIL   2 CLI ERROR   3 INCONCLUSIVE (不得当作通过)

fn cli_exit(code : Int32) -> Unit {
  @sys.exit(code)
}

///|
/// Print available check categories (L1: spec-driven).
fn list_checks() -> Unit {
  let checks = @lib.list_checks_spec()
  println("mcpconftest check categories (\{checks.length()} items, spec-driven):")
  for c in checks {
    println("  - \{c}")
  }
}

///|
/// Conformance verdict of a report, as one of three labelled outcomes.
fn conformance_label(verdict : String, hard : Int32, undecided : Int32) -> String {
  if verdict == "fail" {
    "NON-COMPLIANT (\{hard} 项 HARD 违规)"
  } else if verdict == "inconclusive" {
    "INCONCLUSIVE (\{undecided} 项未判定)"
  } else {
    "COMPLIANT (\{undecided} 项因约束不满足未判定，须人工确认覆盖面)"
  }
}

///|
/// `run` — probe servers, or the built-in fixture in self-test mode.
/// IRON LAW R6: the gate is decided by exactly one axis per mode, printed with
/// that axis's name; no banner ever claims green without naming its axis.
async fn cmd_run(
  servers : Array[String],
  report_dir : String,
  junit : Bool,
  fixture : Bool,
) -> Result[Unit, String] {
  let (all_ok, results, label, observed) = if fixture {
    let r = @lib.run_fixture()
    (r.ok, r.results, r.cmd, r.observed_revision)
  } else {
    @lib.run_probe(servers, report_dir, junit)
  }
  let report = @lib.build_report(results, label, "2026-07-28", @lib.now_iso())
  report.observed_protocol_version = observed
  if fixture && report_dir.length() > 0 {
    match report.write_to_dir(report_dir, junit) {
      Ok(_) => println("report written: \{report_dir}/report.{json,md,html}")
      Err(e) => println("WARN: report write failed: \{e}")
    }
  }
  let verdict = report.verdict()
  let hard = report.hard_fail_count()
  let undecided = report.undecided_count()
  let pass = report.count_of("pass")
  let fail = report.count_of("fail")
  let skip = report.count_of("skip")
  let warn = report.count_of("warn")
  let total = results.length()
  let fp = @lib.specs_fingerprint()
  println("")
  println("subject        : \{label}")
  println("backend        : \{@lib.backend_name()}")
  println("spec fingerprint: \{fp}")
  let observed_text =
    if observed.length() == 0 { "not observed" } else { observed }
  println(
    "protocol: 2026-07-28 (observed: \{observed_text})",
  )
  println(
    "severity counts: pass=\{pass} fail=\{fail} skip=\{skip} warn=\{warn} total=\{total}",
  )
  println("verdict        : \{verdict}")
  println(
    "AXIS2-CONFORMANCE （轴2 服务器合规）: \{conformance_label(verdict, hard, undecided)}",
  )
  if fixture {
    // Self-test mode: the subject under judgement is the probe, not a server.
    let axis1 = if all_ok { "MATCHED" } else { "MISMATCHED" }
    println(
      "AXIS1-SELFTEST （轴1 探测器自检）: \{axis1} （fixture 为故意违规样本，检出的 \{fail} 项 HARD 违规是预期结果）",
    )
    if all_ok {
      println("GATE: PASS (self-test — 探测器按预期检出违规；不表示被测样本合规)")
      cli_exit(0)
    } else {
      println("GATE: FAIL (self-test — 探测器未能复现预期快照，须先修探测器)")
      cli_exit(1)
    }
  } else {
    println("AXIS1-SELFTEST （轴1 探测器自检）: NOT-APPLICABLE （非 --fixture 模式）")
    if verdict == "pass" {
      println("GATE: PASS (conformance — 无 HARD 违规且无未判定的无理由 skip)")
      cli_exit(0)
    } else if verdict == "inconclusive" {
      println(
        "GATE: INCONCLUSIVE (会话未建立或存在无理由 skip，覆盖面未达 100%，禁止当作通过)",
      )
      cli_exit(3)
    } else {
      println("GATE: FAIL (conformance — 存在 HARD 违规)")
      cli_exit(1)
    }
  }
  Ok(())
}

///|
/// `explain-check` — print the decision procedure of one check straight from
/// its spec: normative basis, version/capability/state constraints, and the
/// HARD/SOFT clauses in evaluation order. This is the 判定机制 made executable.
fn cmd_explain(check_id : String) -> Unit {
  if check_id.length() == 0 {
    println("usage: mcpconftest explain-check <check_id>   (见 list-checks)")
    cli_exit(2)
  }
  println(@lib.explain_check(check_id))
}

///|
/// `verify-corpus` — replay every pass/fail contrast case through the spec
/// rules of its check. Expectations come from the directory name only. The gate
/// is three-fold, so a rule that stopped discriminating cannot pass:
///   1. every pass/ case computes pass  (合法行为不被判违规)
///   2. every fail/ case computes fail  (违规行为必被检出)
///   3. both cases exist for every registered check (对照完备)
fn cmd_verify_corpus() -> Unit {
  let outcomes = @lib.corpus_replay_all()
  let rules = @lib.all_spec_rules()
  let mut bad = 0
  let mut missing = 0
  println("corpus replay — 期望取自目录名，用例文件不携带期望判定")
  for o in outcomes {
    if o.computed == "missing" {
      missing += 1
      println("  MISS \{o.check_id} \{o.kind} : \{o.file}")
    } else if o.computed != o.kind {
      bad += 1
      let v = o.violations.join(" | ")
      println(
        "  MISMATCH \{o.check_id} 目录=\{o.kind} 实算=\{o.computed} : \{v}",
      )
    } else {
      let sv = o.soft_violations.join("; ")
      let note =
        if sv.length() > 0 {
          " (soft: \{sv})"
        } else {
          ""
        }
      println("  OK   \{o.check_id} \{o.kind}\{note}")
      if o.kind == "fail" && o.violations.length() > 0 {
        // 违规侧必须点名"是哪一条判据命中的"，否则对照案例只是"两边都不判"。
        for v in o.violations {
          println("       └ 命中判据: \{v}")
        }
      }
    }
  }
  for r in rules {
    let hard = r.decision.hard
    if hard.length() == 0 {
      bad += 1
      println("  NO-RULES \{r.check_id} : decision.hard 为空，规格未表达判据")
    }
  }
  let expected_cases = rules.length() * 2
  println("")
  println(
    "cases replayed : \{outcomes.length()} / \{expected_cases}   rules without hard clauses counted as failures",
  )
  println("mismatch=\{bad} missing=\{missing} rules=\{rules.length()}")
  if missing > 0 || outcomes.length() < expected_cases {
    println("GATE: FAIL (对照案例不完备 — 有规格缺 pass 或 fail 用例)")
    cli_exit(1)
  }
  if bad > 0 {
    println("GATE: FAIL (判据与对照案例不一致 — 规格或语料有一方失真)")
    cli_exit(1)
  }
  println("GATE: PASS (28 类规格的判据对合法/违规两侧均可判定且判对)")
}

///|
/// `verify-specs` — recompute every spec fingerprint from rule content and
/// fail on drift (L4 without the circularity of hashing stored constants).
fn cmd_verify_specs() -> Unit {
  let drift = @lib.spec_fingerprint_drift()
  let n = @lib.all_spec_rules().length()
  println("spec fingerprint recompute — \{n} registered checks")
  if drift.length() > 0 {
    for d in drift {
      println("  DRIFT \{d}")
    }
    println("GATE: FAIL (规格内容已变而指纹未更新)")
    cli_exit(1)
  }
  println("GATE: PASS (每条规格的内容实算指纹 == 存储指纹)")
}

///|
async fn main {
  let args = @env.args()
  // argv layout differs between backends:
  //   js:     [node, bundle.js, <subcmd>, ...]
  //   native: [exe, <subcmd>, ...]
  let keywords = [
    "run", "list-checks", "version", "serve", "explain-check", "verify-corpus",
    "verify-specs",
  ]
  let mut sub_i = -1
  for k in 1..<args.length() {
    if keywords.contains(args[k]) {
      sub_i = k
      break
    }
  }
  if sub_i < 0 {
    println("mcpconftest v\{@lib.version()}")
    println("Usage:")
    println(
      "  moon run cmd -- run [--server <cmd>]+ [--report <dir>] [--junit] [--fixture]",
    )
    println("  moon run cmd -- list-checks")
    println("  moon run cmd -- explain-check <check_id>")
    println("  moon run cmd -- verify-corpus")
    println("  moon run cmd -- verify-specs")
    println("  moon run cmd -- version")
    println("  moon run cmd -- serve")
    println("Exit codes: 0=GATE PASS 1=GATE FAIL 2=CLI ERROR 3=INCONCLUSIVE")
    return
  }
  let subcmd = args[sub_i]
  let mut i = sub_i + 1
  if subcmd == "version" {
    println("mcpconftest v\{@lib.version()} backend=\{@lib.backend_name()}")
  } else if subcmd == "list-checks" {
    list_checks()
  } else if subcmd == "serve" {
    let s = @lib.build_mcp_server() catch {
      _ => panic()
    }
    run_stdio_target(s)
  } else if subcmd == "explain-check" {
    let target = if i < args.length() { args[i] } else { "" }
    cmd_explain(target)
  } else if subcmd == "verify-corpus" {
    cmd_verify_corpus()
  } else if subcmd == "verify-specs" {
    cmd_verify_specs()
  } else if subcmd == "run" {
    let servers : Array[String] = []
    let mut report_dir = "./mcpconftest-report"
    let mut junit = false
    let mut fixture = false
    while i < args.length() {
      if args[i] == "--server" && i + 1 < args.length() {
        servers.push(args[i + 1])
        i += 1
      } else if args[i] == "--report" && i + 1 < args.length() {
        report_dir = args[i + 1]
        i += 1
      } else if args[i] == "--junit" {
        junit = true
      } else if args[i] == "--fixture" {
        fixture = true
      }
      i += 1
    }
    match cmd_run(servers, report_dir, junit, fixture) {
      Ok(_) => ()
      Err(e) => {
        println("ERROR: \{e}")
        cli_exit(2)
      }
    }
  } else {
    println("unknown subcommand: \{subcmd}")
    cli_exit(2)
  }
}

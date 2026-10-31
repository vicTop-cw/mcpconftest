///| Test suite for the decision kernel (in-package tests).
///|
///| Every rule here comes in a pair: one legal transcript that must be judged
///| pass, one violating transcript that must be judged fail. A kernel change
///| that makes a rule vacuous (always pass) or impossible (always fail) turns
///| one half of a pair red — that pairing is the point.

fn str(text : String) -> Json { Json::string(text) }

fn num(value : Int32) -> Json { Json::number(value.to_double()) }

fn boolean(value : Bool) -> Json { @json.to_json(value) }

fn pairs(items : Array[(String, Json)]) -> Json { Json::object(Map(items)) }

fn list_of(items : Array[Json]) -> Json { Json::array(items) }

///| Replay document: {request, response}, the shape corpus cases use.
fn transcript(request : Json, response : Json) -> Json {
  pairs([("request", request), ("response", response)])
}

fn ok_response(inner : Array[(String, Json)]) -> Json {
  pairs([("jsonrpc", str("2.0")), ("result", pairs(inner))])
}

fn err_response(code : Int32, message : String) -> Json {
  pairs([
    ("jsonrpc", str("2.0")),
    ("error", pairs([("code", num(code)), ("message", str(message))])),
  ])
}

fn assertion(op : String, args : Array[(String, String)]) -> @lib.Assertion {
  let map : Map[String, String] = Map([])
  for (k, v) in args {
    ignore(map.set(k, v))
  }
  let a : @lib.Assertion = { op, args: map, }
  a
}

fn any_applies() -> @lib.Applies {
  let a : @lib.Applies = {
    min_revision: "",
    capability: "",
    phase: "",
    transport: "",
    backends: ["js", "native"],
  }
  a
}

fn constrained(
  capability : String,
  min_revision : String,
  phase : String,
  transport : String,
  backends : Array[String],
) -> @lib.Applies {
  let a : @lib.Applies = {
    min_revision,
    capability,
    phase,
    transport,
    backends,
  }
  a
}

fn rules_of(hard : Array[@lib.Assertion]) -> @lib.SpecRules {
  rules_with(hard, any_applies(), "测试用判据")
}

fn rules_with(
  hard : Array[@lib.Assertion],
  applies : @lib.Applies,
  rule_text : String,
) -> @lib.SpecRules {
  let norm : @lib.Norm = {
    operations: ["tools/list"],
    revisions: ["2026-07-28"],
    seps: [],
    rule: rule_text,
  }
  let dec : @lib.Decision = { hard, soft: [], skip_when: "测试用：无额外跳过条件" }
  let r : @lib.SpecRules = {
    check_id: "mcp.test.case",
    category: "test",
    title: "kernel test",
    norm,
    applies,
    decision: dec,
    fingerprint: "",
  }
  r
}

fn probe_ctx(
  revision : String,
  capabilities : Json,
  phase : String,
  transport : String,
  backend : String,
) -> @lib.ProbeContext {
  let c : @lib.ProbeContext = {
    revision,
    declared_capabilities: capabilities,
    phase,
    transport,
    backend,
  }
  c
}

///|
/// json_at walks dotted object paths and refuses to invent values.
test "json_at_path_traversal" {
  let doc = transcript(
    pairs([("method", str("initialize"))]),
    ok_response([("serverInfo", pairs([("name", str("demo"))]))]),
  )
  assert_eq(
    @lib.json_at(doc, "response.result.serverInfo.name"),
    Some(str("demo")),
  )
  assert_true(@lib.json_at(doc, "response.result.missing").is_none())
  assert_true(@lib.json_at(doc, "").is_none())
}

///|
/// Number normalization: 42 and 42.0 are one scalar, so a backend JSON
/// round-trip cannot manufacture a violation.
test "scalar_text_number_normalization" {
  assert_eq(@lib.scalar_text(num(42)), "42")
  assert_eq(@lib.scalar_text(Json::number(42.0)), "42")
  assert_eq(@lib.scalar_text(boolean(true)), "true")
  assert_eq(@lib.scalar_text(str("x")), "x")
}

///|
/// Schema clauses: the legal list passes, the violating one is rejected twice.
test "ops_schema_clauses_pair" {
  let good = transcript(
    pairs([("method", str("tools/list"))]),
    ok_response([
      (
        "tools",
        list_of([pairs([("name", str("a")), ("description", str("d"))])]),
      ),
    ]),
  )
  let bad = transcript(
    pairs([("method", str("tools/list"))]),
    pairs([
      ("jsonrpc", str("1.0")),
      (
        "result",
        pairs([("tools", list_of([pairs([("name", str("a"))])]))]),
      ),
    ]),
  )
  let clauses = [
    assertion("eq", [("path", "response.jsonrpc"), ("value", "2.0")]),
    assertion("nonempty", [("path", "response.result.tools")]),
    assertion(
      "all_items_have",
      [("path", "response.result.tools"), ("field", "description")],
    ),
  ]
  assert_eq(@lib.eval_assertions(clauses, good).length(), 0)
  assert_eq(@lib.eval_assertions(clauses, bad).length(), 2)
}

///|
/// Error-shape clauses are exact opposites on the two transcripts.
test "ops_error_code_pair" {
  let rejected = transcript(pairs([]), err_response(-32601, "not found"))
  let accepted = transcript(pairs([]), ok_response([("ok", boolean(true))]))
  let must_reject = [
    assertion("has_error", []),
    assertion("error_code", [("value", "-32601")]),
  ]
  assert_eq(@lib.eval_assertions(must_reject, rejected).length(), 0)
  assert_eq(@lib.eval_assertions(must_reject, accepted).length(), 2)
  assert_eq(
    @lib.eval_assertions([assertion("no_error", [])], accepted).length(),
    0,
  )
  assert_eq(
    @lib.eval_assertions([assertion("no_error", [])], rejected).length(),
    1,
  )
}

///|
/// An unknown operator is reported as a violation, never as a silent pass.
test "unknown_op_is_a_violation" {
  let out = @lib.eval_assertions(
    [assertion("nonsense_op", [("path", "response")])],
    transcript(pairs([]), ok_response([])),
  )
  assert_eq(out.length(), 1)
  assert_true(out[0].contains("未知算子"))
}

///|
/// implies only constrains the branch it guards: a request that omits its
/// self-description must be rejected, one that carries it must not be.
test "implies_conditional" {
  let clause = [
    assertion(
      "implies",
      [
        ("if", "absent|request._meta.io.modelcontextprotocol/protocolVersion|"),
        ("then", "error_code|response.error.code|-32602"),
      ],
    ),
  ]
  let without_meta = transcript(
    pairs([("method", str("tools/list"))]),
    ok_response([("tools", list_of([]))]),
  )
  let with_meta = transcript(
    pairs([
      ("method", str("tools/list")),
      (
        "_meta",
        pairs([
          ("io.modelcontextprotocol/protocolVersion", str("2026-07-28")),
        ]),
      ),
    ]),
    ok_response([("tools", list_of([]))]),
  )
  assert_eq(@lib.eval_assertions(clause, without_meta).length(), 1)
  assert_eq(@lib.eval_assertions(clause, with_meta).length(), 0)
}

///|
/// SEP-2577: a declared-but-deprecated capability must carry the annotation.
test "deprecated_annotated" {
  let clause = [
    assertion(
      "deprecated_annotated",
      [
        ("path", "response.result.capabilities"),
        ("value", "sampling,roots,logging"),
      ],
    ),
  ]
  let marked = transcript(
    pairs([]),
    ok_response([
      (
        "capabilities",
        pairs([("sampling", pairs([("deprecated", boolean(true))]))]),
      ),
    ]),
  )
  let unmarked = transcript(
    pairs([]),
    ok_response([("capabilities", pairs([("sampling", pairs([]))]))]),
  )
  assert_eq(@lib.eval_assertions(clause, marked).length(), 0)
  assert_eq(@lib.eval_assertions(clause, unmarked).length(), 1)
}

///|
/// Capability constraint: an undeclared capability yields "not decided" —
/// neither a pass nor a violation.
test "gate_capability_constraint" {
  let applies = constrained("logging", "", "", "", ["js", "native"])
  let silent = @lib.gate_applies(
    applies,
    probe_ctx("2026-07-28", pairs([]), "post_initialize", "stdio", "js"),
  )
  let declared = @lib.gate_applies(
    applies,
    probe_ctx(
      "2026-07-28",
      pairs([("logging", pairs([]))]),
      "post_initialize",
      "stdio",
      "js",
    ),
  )
  assert_true(silent.is_some())
  assert_eq(declared, None)
  assert_true(silent.unwrap().contains("logging"))
}

///|
/// Version constraint: an older negotiated revision is out of scope.
test "gate_version_constraint" {
  let applies = constrained("", "2026-07-28", "", "", ["js", "native"])
  assert_true(
    @lib.gate_applies(
      applies,
      probe_ctx("2025-06-18", pairs([]), "post_initialized", "stdio", "js"),
    ).is_some(),
  )
  assert_eq(
    @lib.gate_applies(
      applies,
      probe_ctx("2026-07-28", pairs([]), "post_initialized", "stdio", "js"),
    ),
    None,
  )
}

///|
/// State constraint reads "at least this phase": a check needing the handshake
/// cannot run before it, and still runs after notifications/initialized.
test "gate_phase_constraint" {
  let applies = constrained("", "", "post_initialize", "", ["js", "native"])
  assert_true(
    @lib.gate_applies(
      applies,
      probe_ctx("2026-07-28", pairs([]), "pre_initialize", "stdio", "js"),
    ).is_some(),
  )
  assert_eq(
    @lib.gate_applies(
      applies,
      probe_ctx("2026-07-28", pairs([]), "post_initialized", "stdio", "js"),
    ),
    None,
  )
}

///|
/// Transport and backend constraints come from the spec, not from code.
test "gate_transport_and_backend" {
  let applies = constrained("", "", "", "stdio", ["js"])
  assert_true(
    @lib.gate_applies(
      applies,
      probe_ctx("", pairs([]), "post_initialize", "websocket", "js"),
    ).is_some(),
  )
  assert_true(
    @lib.gate_applies(
      applies,
      probe_ctx("", pairs([]), "post_initialize", "stdio", "native"),
    ).is_some(),
  )
  assert_eq(
    @lib.gate_applies(
      applies,
      probe_ctx("", pairs([]), "post_initialize", "stdio", "js"),
    ),
    None,
  )
}

///|
/// Session state machine: what the server announced becomes the gate input.
test "session_observes_announcement" {
  let session : @lib.Session = {
    next_id: 1,
    alive: false,
    handle_id: -1,
    transport: @lib.Stdio,
    phase: @lib.phase_pre_initialize(),
    negotiated_revision: "",
    declared_capabilities: Json::null(),
  }
  assert_eq(session.transport_text(), "stdio")
  assert_eq(session.probe_context().backend, @lib.backend_name())
  session.observe_announcement(
    pairs([
      (
        "result",
        pairs([
          ("protocolVersion", str("2026-07-28")),
          ("capabilities", pairs([("tools", pairs([]))])),
        ]),
      ),
    ]),
  )
  assert_eq(session.phase, @lib.phase_post_initialize())
  assert_eq(session.negotiated_revision, "2026-07-28")
  session.mark_initialized()
  assert_eq(session.phase, @lib.phase_post_initialized())
  assert_true(session.probe_context().declared_capabilities is Json::Object(_))
}

///|
/// Corpus replay: one rule set must pass the legal transcript and reject the
/// violating one. This is the contrast-case contract in a single place.
test "replay_doc_discriminates" {
  let rules = rules_of([
    assertion("no_error", []),
    assertion("nonempty", [("path", "response.result.serverInfo.name")]),
    assertion(
      "eq",
      [("path", "response.result.protocolVersion"), ("value", "2026-07-28")],
    ),
  ])
  let legal = transcript(
    pairs([("method", str("initialize"))]),
    ok_response([
      ("serverInfo", pairs([("name", str("demo"))])),
      ("protocolVersion", str("2026-07-28")),
    ]),
  )
  let violating = transcript(
    pairs([("method", str("initialize"))]),
    ok_response([
      ("serverInfo", pairs([("name", str(""))])),
      ("protocolVersion", str("2025-06-18")),
    ]),
  )
  let good = @lib.replay_doc(rules, "pass", legal)
  let bad = @lib.replay_doc(rules, "fail", violating)
  assert_eq(good.computed, "pass")
  assert_eq(good.violations.length(), 0)
  assert_eq(bad.computed, "fail")
  assert_eq(bad.violations.length(), 2)
  assert_eq(bad.file, "corpus/mcp.test.case/fail/01.json")
}

///|
/// A vacuous rule set rejects nothing, which is why the corpus gate refuses to
/// count a check whose decision.hard is empty.
test "empty_rules_reject_nothing" {
  let out = @lib.replay_doc(
    rules_of([]),
    "fail",
    transcript(pairs([]), err_response(-32601, "nope")),
  )
  assert_eq(out.computed, "pass")
  assert_eq(out.violations.length(), 0)
}

///|
/// Spec text is parsed into the constraint and decision blocks the engine uses.
test "parse_spec_rules_reads_all_blocks" {
  let spec_json = pairs([
    ("check_id", str("mcp.demo.check")),
    ("category", str("demo")),
    ("title", str("示例")),
    (
      "norm",
      pairs([
        ("operations", list_of([str("tools/list")])),
        ("protocol_revisions", list_of([str("2026-07-28")])),
        ("seps", list_of([str("SEP-2549")])),
        ("rule", str("列表响应必须携带 ttlMs")),
      ]),
    ),
    (
      "applies",
      pairs([
        ("min_revision", str("2026-07-28")),
        ("capability", str("tools")),
        ("phase", str("post_initialize")),
        ("transport", str("")),
        ("backends", list_of([str("js"), str("native")])),
      ]),
    ),
    (
      "decision",
      pairs([
        (
          "hard",
          list_of([
            pairs([
              ("op", str("present")),
              ("path", str("response.result.tools")),
            ]),
          ]),
        ),
        ("soft", list_of([])),
        ("skip_when", str("服务器未声明 tools 能力")),
      ]),
    ),
    ("fingerprint", str("sha256:abc")),
    ("version", str("0.9.0")),
  ])
  let parsed = @lib.parse_spec_rules(spec_json.stringify())
  assert_true(parsed.is_some())
  let rules = parsed.unwrap()
  assert_eq(rules.check_id, "mcp.demo.check")
  assert_eq(rules.norm.seps[0], "SEP-2549")
  assert_eq(rules.applies.capability, "tools")
  assert_eq(rules.applies.phase, "post_initialize")
  assert_eq(rules.decision.hard.length(), 1)
  assert_eq(rules.decision.hard[0].op, "present")
  assert_true(@lib.parse_spec_rules("").is_none())
}

///|
/// The fingerprint is computed from deciding content only: a rule edit or a
/// version/capability/state constraint edit moves it; the display title does
/// not enter the judgement basis at all. Without this, L4 stays circular.
test "fingerprint_tracks_deciding_content" {
  let no_clause = [assertion("no_error", [])]
  let fp_base = @lib.spec_fingerprint_compute(rules_of(no_clause))
  assert_true(fp_base.starts_with("sha256:"))
  let changed = rules_with(
    [assertion("has_error", [])],
    any_applies(),
    "测试用判据",
  )
  assert_true(@lib.spec_fingerprint_compute(changed) != fp_base)
  let cap_gate = rules_with(
    no_clause,
    constrained("logging", "", "", "", ["js", "native"]),
    "测试用判据",
  )
  assert_true(@lib.spec_fingerprint_compute(cap_gate) != fp_base)
  let rev_gate = rules_with(
    no_clause,
    constrained("", "2026-07-28", "", "", ["js", "native"]),
    "测试用判据",
  )
  assert_true(@lib.spec_fingerprint_compute(rev_gate) != fp_base)
  let phase_gate = rules_with(
    no_clause,
    constrained("", "", "post_initialized", "", ["js", "native"]),
    "测试用判据",
  )
  assert_true(@lib.spec_fingerprint_compute(phase_gate) != fp_base)
  let rule_gate = rules_with(no_clause, any_applies(), "换了判据文字")
  assert_true(@lib.spec_fingerprint_compute(rule_gate) != fp_base)
}

///|
/// R6: an empty run decided nothing, so it cannot be read as compliance.
test "empty_run_is_inconclusive" {
  let report = @lib.build_report([], "no server", "2026-07-28", "now")
  assert_eq(report.verdict(), "inconclusive")
  assert_eq(report.hard_fail_count(), 0)
  assert_eq(report.undecided_count(), 0)
}

///|
/// R6: only a HARD violation blocks a pass verdict; SOFT ones still count.
test "hard_vs_soft_blocking_rules" {
  let soft_only = @lib.build_report(
    [
      @lib.CheckResult::pass("a", "ok"),
      @lib.CheckResult::soft_fail("b", "建议性偏差", "ev"),
    ],
    "s",
    "2026-07-28",
    "now",
  )
  assert_eq(soft_only.verdict(), "pass")
  assert_eq(soft_only.hard_fail_count(), 0)
  assert_eq(soft_only.count_of("fail"), 1)
  let with_hard = @lib.build_report(
    [@lib.CheckResult::hard_fail("c", "硬违", "ev")],
    "s",
    "2026-07-28",
    "now",
  )
  assert_eq(with_hard.verdict(), "fail")
  assert_eq(with_hard.hard_fail_count(), 1)
}

///|
/// R6: a server we could never talk to is not a non-compliant server. The probe
/// records the transport failures as evidence, but the run must be called
/// inconclusive so "fix until green" cannot be satisfied by blaming the target.
test "unestablished_session_is_inconclusive" {
  let rows = [
    @lib.CheckResult::fail("init.timeout", "spawn failed", ""),
    @lib.CheckResult::skip_with_reason(
      "session.not_established", "会话未建立，其余检查全部未执行", "initialize 无合法响应",
    ),
  ]
  let report = @lib.build_report(rows, "dead server", "2026-07-28", "now")
  assert_eq(report.verdict(), "inconclusive")
  // 对照：同样的硬违，若会话已建立，就必须是不合规而不是不可判定
  let established = @lib.build_report(
    [@lib.CheckResult::fail("init.jsonrpc", "expected jsonrpc=2.0", "ev")],
    "live server",
    "2026-07-28",
    "now",
  )
  assert_eq(established.verdict(), "fail")
}

///|
/// R1: a skip without a reason makes the verdict inconclusive, so narrow
/// coverage cannot be reported as compliance; a reasoned skip is honest.
test "unreasoned_skip_is_inconclusive" {
  let r = @lib.build_report(
    [@lib.CheckResult::skip("a", "无理由跳过")],
    "s",
    "2026-07-28",
    "now",
  )
  assert_eq(r.verdict(), "inconclusive")
  let ok_skip = @lib.build_report(
    [
      @lib.CheckResult::skip_with_reason(
        "a", "未判定", "服务器未声明 logging 能力",
      ),
    ],
    "s",
    "2026-07-28",
    "now",
  )
  assert_eq(ok_skip.verdict(), "pass")
  assert_eq(ok_skip.undecided_count(), 1)
}

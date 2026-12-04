///| MCP server builder — exposes mcpconftest as an MCP stdio server.

///| Registers four protocol-facing tools:

///|   - run_probe: run the conformance probe against one or more servers

///|   - list_checks: list the 28 conformance checks (spec-driven)

///|   - explain_check: render one check's spec decision procedure

///|   - version: report the server version

///|

///| Then mounts the seven internal `mcpcf.*` tools via `with_mcpcf_tools`

///| (ops_init / run_batch / verify / circuit / report / review / watchdog),

///| backed by the self-implemented OpsEngine (src/lib/ops_*.mbt, aligned with

///| fist-mbt 0.3.6 semantics, no external fist-mbt dependency).

///|

///| The returned `@mcp.MCPServer` is driven by the target-specific stdio

///| loop in `cmd/serve_io_js.mbt` / `cmd/serve_io_native.mbt`.

///| Metadata for the 28 conformance check categories exposed by list_checks.

///| Spec-driven: delegates to specs.list_checks_meta_json() so the serve

///| tool output always matches the CLI list-checks catalog (19 stateful +

///|
/// 9 stateless categories, single source of truth L1).
pub fn list_checks_meta() -> Json {
  list_checks_meta_json()
}

///|
/// Build the MCP server with the run_probe / list_checks / version tools.
pub fn build_mcp_server() -> @mcp.MCPServer raise @mcp_types.MCPError {
  let s0 = @mcp.MCPServer::MCPServer("mcpconftest", version())
  let s1 = s0.tool(
    "run_probe",
    "Run the MCP protocol conformance probe against one or more servers. Parameters: servers (array of launch command strings, e.g. [\"node server.js\"]), report_dir (directory for report files), junit (boolean, also write JUnit XML). Returns JSON with per-server pass/fail/skip/warn counts, failed check names, and report path.",
    Json::object({
      "type": Json::string("object"),
      "properties": Json::object({
        "servers": Json::object({
          "type": Json::string("array"),
          "items": Json::object({ "type": Json::string("string") }),
          "description": Json::string(
            "Server launch commands, e.g. [\"node server.js\"]",
          ),
        }),
        "report_dir": Json::object({
          "type": Json::string("string"),
          "description": Json::string(
            "Directory to write report files (report.json/md/html, optional JUnit)",
          ),
        }),
        "junit": Json::object({
          "type": Json::string("boolean"),
          "description": Json::string("Also write report-junit.xml"),
        }),
      }),
    }),
    async fn(
      _ctx : @mcp.RequestContext,
      args : Json,
    ) -> Result[@mcp.ToolResult, @mcp_types.MCPError] {
      let servers = parse_servers(args)
      if servers.length() == 0 {
        return Err(
          @mcp_types.ToolError("servers must be a non-empty array of strings"),
        )
      }
      let report_dir = parse_string(args, "report_dir", "")
      let junit = parse_bool(args, "junit", false)
      let (ok, results, label, observed) = run_probe(servers, report_dir, junit)
      let report = build_report(results, label, "2026-07-28", now_iso())
      report.observed_protocol_version = observed
      let verdict = report.verdict()
      let failed : Array[String] = []
      for r in results {
        if r.severity == Fail {
          failed.push(r.name)
        }
      }
      let m : Map[String, Json] = Map([])
      m.set("server", Json::string(label))
      m.set("ok", Json::boolean(ok))
      m.set("verdict", Json::string(verdict))
      m.set(
        "conformance",
        Json::string(
          if verdict == "fail" {
            "NON-COMPLIANT"
          } else if verdict == "inconclusive" {
            "INCONCLUSIVE"
          } else {
            "COMPLIANT"
          },
        ),
      )
      m.set(
        "gate_note",
        Json::string(
          "verdict 只由规格 HARD 违规与无理由 skip 决定；ok 是探测器自检轴（fixture 模式）结论，两轴不得互替",
        ),
      )
      m.set("hard_violations", Json::number(report.hard_fail_count().to_double()))
      m.set("undecided", Json::number(report.undecided_count().to_double()))
      m.set("spec_fingerprint", Json::string(report.spec_fingerprint))
      m.set("observed_protocol_version", Json::string(observed))
      m.set("pass", Json::number(count(results, "pass").to_double()))
      m.set("fail", Json::number(count(results, "fail").to_double()))
      m.set("skip", Json::number(count(results, "skip").to_double()))
      m.set("warn", Json::number(count(results, "warn").to_double()))
      m.set("total", Json::number(results.length().to_double()))
      m.set("failed", Json::array(failed.map(fn(n) { Json::string(n) })))
      if report_dir.is_empty() {
        m.set("report_path", Json::null())
      } else {
        m.set("report_path", Json::string(report_dir + "/report.json"))
      }
      Ok(@mcp.ToolResult::text(Json::object(m).stringify()))
    },
  )
  let s2 = s1.tool(
    "list_checks",
    "List the conformance check categories that run_probe executes.",
    Json::object({
      "type": Json::string("object"),
      "properties": Json::object({}),
    }),
    fn(
      _ctx : @mcp.RequestContext,
      _args : Json,
    ) -> Result[@mcp.ToolResult, @mcp_types.MCPError] {
      Ok(@mcp.ToolResult::text(list_checks_meta().stringify()))
    },
  )
  let s3 = s2.tool(
    "version",
    "Report the mcpconftest server version.",
    Json::object({
      "type": Json::string("object"),
      "properties": Json::object({}),
    }),
    fn(
      _ctx : @mcp.RequestContext,
      _args : Json,
    ) -> Result[@mcp.ToolResult, @mcp_types.MCPError] {
      Ok(@mcp.ToolResult::text(Json::string(version()).stringify()))
    },
  )
  let s4 = s3.tool(
    "explain_check",
    "Print the decision procedure of one check, straight from its spec: normative basis (protocol revisions + SEP + rule), the version/capability/state constraints that decide whether it can run at all, and its HARD/SOFT clauses in evaluation order. Use this to see why a check passed, failed, or was skipped.",
    Json::object({
      "type": Json::string("object"),
      "properties": Json::object({
        "check_id": Json::object({
          "type": Json::string("string"),
          "description": Json::string(
            "Check id as listed by list_checks, e.g. mcp.stateless.missing_capability",
          ),
        }),
      }),
    }),
    fn(
      _ctx : @mcp.RequestContext,
      args : Json,
    ) -> Result[@mcp.ToolResult, @mcp_types.MCPError] {
      let check_id = parse_string(args, "check_id", "")
      if check_id.length() == 0 {
        return Err(
          @mcp_types.ToolError("check_id must be a non-empty string")
        )
      }
      Ok(@mcp.ToolResult::text(explain_check(check_id)))
    },
  )
  with_mcpcf_tools(s4)
}

///|
/// Extract the servers array from tool arguments.
fn parse_servers(args : Json) -> Array[String] {
  match args {
    Object(m) =>
      match m.get("servers") {
        Some(Array(a)) => {
          let out : Array[String] = []
          for j in a {
            match j {
              String(s) => out.push(s)
              _ => ()
            }
          }
          out
        }
        _ => []
      }
    _ => []
  }
}

///|
/// Extract a string field from tool arguments.
fn parse_string(args : Json, key : String, default : String) -> String {
  match args {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => default
      }
    _ => default
  }
}

///|
/// Extract a boolean field from tool arguments.
fn parse_bool(args : Json, key : String, default : Bool) -> Bool {
  match args {
    Object(m) =>
      match m.get(key) {
        Some(True) => true
        Some(False) => false
        _ => default
      }
    _ => default
  }
}

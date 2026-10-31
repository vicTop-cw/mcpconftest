///| JSON-RPC session driver — supports stdio and WebSocket transports on both

///| the js and native backends. All low-level I/O goes through the `io_*`

///| abstraction (session_io_js.mbt / session_io_native.mbt), so the driver

///| itself is fully platform-agnostic.
///
/// stdio: spawn child process, speak JSON-RPC over stdin/stdout.
/// WebSocket: connect to ws:// or wss:// URL, speak JSON-RPC over messages.

///|
/// Transport kind.
pub(all) enum Transport {
  Stdio
  WebSocket
}

///|
/// A running session (stdio or WebSocket). The three `observe` fields are what
/// makes the state/version/capability constraints in `specs/**/spec.json`
/// executable: `phase` is the session state machine position,
/// `negotiated_revision` is the protocol version the server actually agreed
/// to, and `declared_capabilities` is the capability object the server
/// published. Checks consult them through `gate_applies` before running.
pub(all) struct Session {
  mut next_id : Int32
  mut alive : Bool
  mut handle_id : Int32
  mut transport : Transport
  mut phase : String
  mut negotiated_revision : String
  mut declared_capabilities : Json
}

///|
/// Session phase texts used by `applies.phase` in the specs.
pub fn phase_pre_initialize() -> String { "pre_initialize" }

///|
pub fn phase_post_initialize() -> String { "post_initialize" }

///|
pub fn phase_post_initialized() -> String { "post_initialized" }

///|
/// Transport name as recorded in `applies.transport`.
pub fn Session::transport_text(self : Session) -> String {
  match self.transport {
    Stdio => "stdio"
    WebSocket => "websocket"
  }
}

///|
/// Record what the server announced in an initialize / server/discover result:
/// protocol version, capability object, and the phase advance.
pub fn Session::observe_announcement(self : Session, resp : Json) -> Unit {
  match resp {
    Json::Object(top) =>
      match top.get("result") {
        Some(Json::Object(r)) => {
          match r.get("protocolVersion") {
            Some(Json::String(v)) => self.negotiated_revision = v
            _ => ()
          }
          match r.get("capabilities") {
            Some(c) => self.declared_capabilities = c
            None => ()
          }
          self.phase = phase_post_initialize()
        }
        _ => ()
      }
    _ => ()
  }
}

///|
/// Advance the session state after notifications/initialized has been sent.
pub fn Session::mark_initialized(self : Session) -> Unit {
  self.phase = phase_post_initialized()
}

///|
/// The constraint context of this session, for `gate_applies`.
pub fn Session::probe_context(self : Session) -> ProbeContext {
  {
    revision: self.negotiated_revision,
    declared_capabilities: self.declared_capabilities,
    phase: self.phase,
    transport: self.transport_text(),
    backend: backend_name(),
  }
}

///|
/// Spawn a new stdio session with the given command (e.g. "node server.js").
pub async fn Session::new(cmd : String) -> Session {
  let parts = cmd.split(" ")
  let argv : Array[String] = []
  for p in parts {
    argv.push(p.to_owned())
  }
  let handle_id = io_spawn(argv, ".") catch { _ => -1 }
  {
    next_id: 1,
    alive: handle_id >= 0,
    handle_id,
    transport: Stdio,
    phase: phase_pre_initialize(),
    negotiated_revision: "",
    declared_capabilities: Json::null(),
  }
}

///|
/// Connect to a WebSocket MCP server.
pub async fn Session::new_ws(url : String) -> Session {
  let handle_id = io_ws_connect(url) catch { _ => -1 }
  {
    next_id: 1,
    alive: handle_id >= 0,
    handle_id,
    transport: WebSocket,
    phase: phase_pre_initialize(),
    negotiated_revision: "",
    declared_capabilities: Json::null(),
  }
}

///| Inject the default per-request self-description into params. 2026-07-28

///| requires every request to carry protocol version / client identity /

///|
/// client capabilities in `_meta`; existing _meta keys are preserved.
fn fill_meta(params : Json) -> Json {
  let base_meta = Json::object({
    "io.modelcontextprotocol/protocolVersion": Json::string("2026-07-28"),
    "io.modelcontextprotocol/clientInfo": Json::object({
      "name": Json::string("mcpconftest"),
      "version": Json::string(version()),
    }),
    "io.modelcontextprotocol/clientCapabilities": Json::object({}),
  })
  match params {
    Json::Object(m) => {
      let m2 = m.copy()
      match m2.get("_meta") {
        Some(Json::Object(meta)) => {
          let meta2 = meta.copy()
          if meta2.get("io.modelcontextprotocol/protocolVersion") is None {
            meta2.set(
              "io.modelcontextprotocol/protocolVersion",
              Json::string("2026-07-28"),
            )
          }
          if meta2.get("io.modelcontextprotocol/clientInfo") is None {
            meta2.set(
              "io.modelcontextprotocol/clientInfo",
              Json::object({
                "name": Json::string("mcpconftest"),
                "version": Json::string(version()),
              }),
            )
          }
          if meta2.get("io.modelcontextprotocol/clientCapabilities") is None {
            meta2.set(
              "io.modelcontextprotocol/clientCapabilities",
              Json::object({}),
            )
          }
          m2.set("_meta", Json::object(meta2))
        }
        _ => m2.set("_meta", base_meta)
      }
      Json::object(m2)
    }
    _ => Json::object({ "_meta": base_meta })
  }
}

///|
/// Send a JSON-RPC request, wait for response with timeout.
pub async fn Session::request(
  self : Session,
  meth : String,
  params : Json,
  timeout_ms : Int32,
) -> Result[String, String] {
  let id = self.next_id
  self.next_id += 1
  let req_str = match self.transport {
    Stdio => {
      let params2 = fill_meta(params)
      Json::object({
        "jsonrpc": Json::string("2.0"),
        "id": Json::number(id.to_double()),
        "method": Json::string(meth),
        "params": params2,
      }).stringify() +
      "\n"
    }
    WebSocket => {
      let params2 = fill_meta(params)
      Json::object({
        "jsonrpc": Json::string("2.0"),
        "id": Json::number(id.to_double()),
        "method": Json::string(meth),
        "params": params2,
      }).stringify()
    }
  }
  match self.transport {
    Stdio => {
      ignore(io_write(self.handle_id, req_str) catch { _ => -1 })
      let line = io_read_line(self.handle_id, timeout_ms) catch {
        _ => return Err("read failed")
      }
      if line == "__MCP_TIMEOUT__" {
        Err("timeout after \{timeout_ms}ms")
      } else if line == "__MCP_ERROR__" {
        Err("read error (session invalid)")
      } else {
        Ok(line)
      }
    }
    WebSocket => {
      ignore(
        io_ws_write(self.handle_id, req_str) catch {
          _ => return Err("write failed")
        },
      )
      let resp = io_ws_read(self.handle_id, timeout_ms) catch {
        _ => return Err("read failed")
      }
      if resp == "__MCP_TIMEOUT__" {
        Err("timeout after \{timeout_ms}ms")
      } else if resp == "__MCP_ERROR__" {
        Err("read error (session invalid)")
      } else {
        Ok(resp)
      }
    }
  }
}

///| Send a raw JSON-RPC message (single object or batch array) and read one

///| response line. Used by checks that need explicit control over id values

///|
/// (id-matching, batch) which the auto-incrementing `request` cannot provide.
pub async fn Session::request_raw(
  self : Session,
  raw : String,
  timeout_ms : Int32,
) -> Result[String, String] {
  match self.transport {
    Stdio => {
      ignore(io_write(self.handle_id, raw + "\n") catch { _ => -1 })
      let line = io_read_line(self.handle_id, timeout_ms) catch {
        _ => return Err("read failed")
      }
      if line == "__MCP_TIMEOUT__" {
        Err("timeout after \{timeout_ms}ms")
      } else if line == "__MCP_ERROR__" {
        Err("read error (session invalid)")
      } else {
        Ok(line)
      }
    }
    WebSocket => {
      ignore(
        io_ws_write(self.handle_id, raw) catch {
          _ => return Err("write failed")
        },
      )
      let resp = io_ws_read(self.handle_id, timeout_ms) catch {
        _ => return Err("read failed")
      }
      if resp == "__MCP_TIMEOUT__" {
        Err("timeout after \{timeout_ms}ms")
      } else if resp == "__MCP_ERROR__" {
        Err("read error (session invalid)")
      } else {
        Ok(resp)
      }
    }
  }
}

///|
/// Send a JSON-RPC notification (no response expected).
pub async fn Session::notify(
  self : Session,
  meth : String,
  params : Json,
) -> Result[Unit, String] {
  let s = Json::object({
    "jsonrpc": Json::string("2.0"),
    "method": Json::string(meth),
    "params": params,
  }).stringify()
  match self.transport {
    Stdio => {
      let s2 = s + "\n"
      ignore(io_write(self.handle_id, s2) catch { _ => -1 })
    }
    WebSocket =>
      ignore(
        io_ws_write(self.handle_id, s) catch {
          _ => return Err("write failed")
        },
      )
  }
  Ok(())
}

///|
/// Close the session (kill child or close WebSocket).
pub async fn Session::close(self : Session) -> Result[Unit, String] {
  match self.transport {
    Stdio => ignore(io_close(self.handle_id) catch { _ => -1 })
    WebSocket => ignore(io_ws_close(self.handle_id) catch { _ => -1 })
  }
  self.alive = false
  Ok(())
}

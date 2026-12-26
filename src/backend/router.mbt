///|
/// Shared application state and HTTP router for the DooTask Inventory & Warehouse MoonBit Native server.

///|
pub struct AppState {
  config : AppConfig
  store : Store
  auth : @plugin_kit.AuthStore
  service_tokens : @plugin_kit.ServiceTokenManager
  downloads : @plugin_kit.ShortLinkStore
  mut auth_hook : ((String) -> AuthUser?)?
  mut notify_hook : ((Int32, String) -> Bool)?
  mut badge_hook : ((Int32, Int32) -> Unit)?
}

///|
pub fn AppState::init(config : AppConfig) -> AppState raise @plugin_kit.ApiFail {
  let store = Store::open(config.db_path, skip_seed=config.skip_seed)
  let auth = @plugin_kit.AuthStore::new(
    dootask_server=config.dootask_server,
    admin_user_ids=config.admin_user_ids,
    dev_bypass_auth=config.dev_bypass_auth,
  )
  let service_tokens = @plugin_kit.ServiceTokenManager::new(
    dootask_server=config.dootask_server,
    appid=config.app_id,
    secret=config.app_secret,
  )
  let downloads = @plugin_kit.ShortLinkStore::new()
  {
    config,
    store,
    auth,
    service_tokens,
    downloads,
    auth_hook: None,
    notify_hook: None,
    badge_hook: None,
  }
}

///|
pub fn AppState::close(self : AppState) -> Unit {
  self.store.close()
}

///|
pub fn AppState::set_auth_hook(
  self : AppState,
  hook : ((String) -> AuthUser?)?,
) -> Unit {
  self.auth_hook = hook
}

///|
pub fn AppState::set_notify_hook(
  self : AppState,
  hook : ((Int32, String) -> Bool)?,
) -> Unit {
  self.notify_hook = hook
}

///|
pub fn AppState::set_badge_hook(
  self : AppState,
  hook : ((Int32, Int32) -> Unit)?,
) -> Unit {
  self.badge_hook = hook
}

///|
async fn drain_body(body_reader : &@io.Reader) -> Unit {
  let _ = body_reader.read_all() catch { _ => return }
}

///|
async fn send_err(
  conn : @http.ServerConnection,
  err : @plugin_kit.ApiFail,
) -> Unit {
  let code = @plugin_kit.api_fail_code(err)
  let msg = @plugin_kit.api_fail_message(err)
  let status = @plugin_kit.api_fail_status(err)
  let obj : Map[String, Json] = Map([])
  obj["error"] = Json::string(msg)
  obj["code"] = Json::string(code)
  obj["message"] = Json::string(msg)
  @plugin_kit.send_json(conn, status, Json::object(obj))
}

///|
async fn send_err_code(
  conn : @http.ServerConnection,
  status : Int32,
  code : String,
  msg : String,
) -> Unit {
  let obj : Map[String, Json] = Map([])
  obj["error"] = Json::string(msg)
  obj["code"] = Json::string(code)
  obj["message"] = Json::string(msg)
  @plugin_kit.send_json(conn, status, Json::object(obj))
}

///|
async fn read_optional_json_object(
  body_reader : &@io.Reader,
  max_bytes~ : Int = 4 * 1024 * 1024,
) -> Map[String, Json] raise @plugin_kit.ApiFail {
  let bytes = @plugin_kit.read_body_bytes(body_reader, max_bytes)
  let raw = @utf8.decode(bytes) catch {
    _ => raise @plugin_kit.BadRequest("INVALID_UTF8", "请求体不是有效的 UTF-8")
  }
  let trimmed = raw.trim().to_owned()
  if trimmed == "" {
    return Map([])
  }
  let parsed = @json.parse(trimmed) catch {
    _ => raise @plugin_kit.BadRequest("INVALID_JSON", "请求体必须为 JSON")
  }
  match parsed {
    Object(m) => m
    _ => raise @plugin_kit.BadRequest("INVALID_JSON", "请求体必须为 JSON 对象")
  }
}

///|
async fn AppState::authenticate_request(
  self : AppState,
  headers : Map[@http.CaseInsensitiveString, String],
) -> AuthUser raise @plugin_kit.ApiFail {
  if self.auth_hook is Some(hook) {
    match @plugin_kit.extract_bearer_token(headers) {
      None => raise @plugin_kit.Unauthorized("未提供有效的身份令牌")
      Some(tok) =>
        match hook(tok) {
          Some(u) => {
            if u.is_admin {
              self.store.record_known_admin(u.userid) catch { _ => () }
            }
            return u
          }
          None => raise @plugin_kit.Unauthorized("身份令牌无效或已过期")
        }
    }
  }
  let u = self.auth.authenticate(headers)
  let nick = u.nickname.trim().to_owned()
  let avatar = normalize_avatar(
    u.userimg,
    dootask_server=self.config.dootask_server,
  )
  let resolved_nick = if nick == "" { "用户#\{u.userid}" } else { nick }
  if u.is_admin {
    self.store.record_known_admin(u.userid) catch { _ => () }
  }
  {
    userid: u.userid,
    nickname: resolved_nick,
    email: u.email,
    avatar,
    is_admin: u.is_admin,
    token: u.token,
  }
}

///|
fn normalize_api_pathname(pathname : String) -> String {
  if pathname == "/apps/inventory/api" {
    return "/api"
  }
  if pathname.has_prefix("/apps/inventory/api/") {
    return pathname[15:].to_owned()
  }
  pathname
}

///|
fn compact_date_str(iso_date : String) -> String {
  iso_date.replace_all(old="-", new="")
}

///|
fn parse_save_warehouse(body : Map[String, Json]) -> SaveWarehouseInput {
  {
    code: json_str(body, "code", ""),
    name: json_str(body, "name", ""),
    location: json_str(body, "location", ""),
    manager_id: json_int(body, "managerId", 0),
    manager_name: json_str(body, "managerName", ""),
    remark: json_str(body, "remark", ""),
  }
}

///|
fn parse_save_partner(body : Map[String, Json]) -> SavePartnerInput {
  {
    partner_type: json_str(body, "partnerType", "supplier"),
    code: json_str(body, "code", ""),
    name: json_str(body, "name", ""),
    contact_name: json_str(body, "contactName", ""),
    phone: json_str(body, "phone", ""),
    email: json_str(body, "email", ""),
    payment_terms: json_str(body, "paymentTerms", ""),
    address: json_str(body, "address", ""),
    remark: json_str(body, "remark", ""),
  }
}

///|
fn parse_save_sku(body : Map[String, Json]) -> SaveSkuInput {
  {
    sku_code: json_str(body, "skuCode", ""),
    name: json_str(body, "name", ""),
    spec: json_str(body, "spec", ""),
    category: json_str(body, "category", "未分类"),
    unit: json_str(body, "unit", "件"),
    min_stock: json_double(body, "minStock", 0.0),
    max_stock: json_double(body, "maxStock", 0.0),
    ref_purchase_price: json_double(body, "refPurchasePrice", 0.0),
    ref_sale_price: json_double(body, "refSalePrice", 0.0),
    barcode: json_str(body, "barcode", ""),
    remark: json_str(body, "remark", ""),
  }
}

///|
fn parse_create_order(body : Map[String, Json]) -> CreateOrderInput {
  let items : Array[CreateOrderItemInput] = []
  match body.get("items") {
    Some(Array(arr)) =>
      for it in arr {
        if it is Object(im) {
          items.push({
            sku_id: json_str(im, "skuId", ""),
            quantity: json_double(im, "quantity", 0.0),
            actual_qty: json_double(im, "actualQty", 0.0),
            unit_price: json_double(im, "unitPrice", 0.0),
            remark: json_str(im, "remark", ""),
          })
        }
      }
    _ => ()
  }
  {
    order_type: json_str(body, "orderType", ""),
    warehouse_id: json_str(body, "warehouseId", ""),
    target_warehouse_id: json_str(body, "targetWarehouseId", ""),
    partner_id: json_str(body, "partnerId", ""),
    recipient_id: json_int(body, "recipientId", 0),
    recipient_name: json_str(body, "recipientName", ""),
    biz_date: json_str(body, "bizDate", today_iso_date()),
    remark: json_str(body, "remark", ""),
    items,
  }
}

///|
/// Main HTTP request dispatcher for API routes and static SPA files.
pub async fn AppState::handle_request(
  self : AppState,
  req : @http.Request,
  body_reader : &@io.Reader,
  conn : @http.ServerConnection,
) -> Unit {
  let (raw_pathname, query) = @plugin_kit.parse_target(req.path)
  let api_path = normalize_api_pathname(raw_pathname)

  // Non-API routes -> static file server with zero-CPU .br/.gz negotiation & SPA fallback
  if !api_path.has_prefix("/api/") && api_path != "/api" {
    drain_body(body_reader)
    match req.meth {
      @http.Get =>
        @plugin_kit.serve_static_with_headers(
          self.config.static_dir,
          "/apps/inventory",
          raw_pathname,
          false,
          req.headers,
          conn,
        )
      @http.Head =>
        @plugin_kit.serve_static_with_headers(
          self.config.static_dir,
          "/apps/inventory",
          raw_pathname,
          true,
          req.headers,
          conn,
        )
      _ => send_err_code(conn, 405, "METHOD_NOT_ALLOWED", "Method not allowed")
    }
    return
  }

  let segs = @plugin_kit.split_path_segments(api_path)

  // ---- 1. Public unauthenticated endpoints ----

  // GET /api/health
  if segs.length() == 2 && segs[1] == "health" && req.meth == @http.Get {
    drain_body(body_reader)
    let data : Map[String, Json] = Map([])
    data["ok"] = Json::boolean(true)
    data["app"] = Json::string("inventory")
    data["version"] = Json::string(self.config.version)
    data["timestamp"] = Json::number(@plugin_kit.now_ms().to_double())
    @plugin_kit.send_json(conn, 200, Json::object(data))
    return
  }

  // GET|HEAD /api/downloads/:token (60s one-time short link)
  if segs.length() == 3 &&
    segs[1] == "downloads" &&
    (req.meth == @http.Get || req.meth == @http.Head) {
    drain_body(body_reader)
    let token = segs[2]
    let is_head = req.meth == @http.Head
    self.downloads.serve(token, conn, consume=!is_head, is_head~)
    return
  }

  // ---- 2. Authenticate all remaining /api/* endpoints ----
  let user = self.authenticate_request(req.headers) catch {
    e => {
      drain_body(body_reader)
      send_err(conn, e)
      return
    }
  }

  try {
    // GET /api/me
    if segs.length() == 2 && segs[1] == "me" && req.meth == @http.Get {
      drain_body(body_reader)
      let low_count = self.store.count_low_stock_skus()
      let settings = self.store.get_app_settings(
        self.config.default_alert_dialog_id,
      )
      let data : Map[String, Json] = Map([])
      data["user"] = user.to_json()
      data["isAdmin"] = Json::boolean(user.is_admin)
      data["lowStockCount"] = Json::number(low_count.to_double())
      data["settings"] = settings.to_json()
      data["version"] = Json::string(self.config.version)
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // GET /api/dashboard?days=7|30
    if segs.length() == 2 && segs[1] == "dashboard" && req.meth == @http.Get {
      drain_body(body_reader)
      let days = match query.get("days") {
        Some(s) => @string.parse_int(s) catch { _ => 7 }
        None => 7
      }
      let dash = self.store.get_dashboard(days_req=days)
      @plugin_kit.send_json(conn, 200, dash.to_json())
      return
    }

    // ---- SKUs ----

    // GET /api/skus
    if segs.length() == 2 && segs[1] == "skus" && req.meth == @http.Get {
      drain_body(body_reader)
      let category = query.get("category").unwrap_or("all")
      let warehouse_id = query.get("warehouseId").unwrap_or("all")
      let stock_status = query.get("stockStatus").unwrap_or("all")
      let keyword = query.get("keyword").unwrap_or("")
      let items = self.store.list_skus(
        category~,
        warehouse_id~,
        stock_status~,
        keyword~,
      )
      let cats : Array[String] = []
      let all_skus = self.store.list_skus()
      for s in all_skus {
        if !cats.contains(s.category) {
          cats.push(s.category)
        }
      }
      let data : Map[String, Json] = Map([])
      data["items"] = Json::array(items.map(s => s.to_json()))
      data["categories"] = Json::array(cats.map(c => Json::string(c)))
      data["total"] = Json::number(items.length().to_double())
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // POST /api/skus
    if segs.length() == 2 && segs[1] == "skus" && req.meth == @http.Post {
      let body = read_optional_json_object(body_reader)
      let id = "sku_" + @plugin_kit.random_hex(6)
      let created = self.store.create_sku(id, parse_save_sku(body))
      let _ = self.refresh_low_stock_badges(extra_user_ids=[user.userid])
      let data : Map[String, Json] = Map([])
      data["item"] = created.to_json()
      @plugin_kit.send_json(conn, 201, Json::object(data))
      return
    }

    // POST /api/skus/import (batch import from parsed .xlsx rows with XSS + formula-injection guard)
    if segs.length() == 3 &&
      segs[1] == "skus" &&
      segs[2] == "import" &&
      req.meth == @http.Post {
      let body = read_optional_json_object(body_reader, max_bytes=8 * 1024 * 1024)
      let rows = match body.get("rows") {
        Some(Array(arr)) => arr
        _ => raise @plugin_kit.BadRequest("EMPTY_IMPORT", "导入数据不能为空")
      }
      if rows.length() > 500 {
        raise @plugin_kit.BadRequest("TOO_MANY_ROWS", "单次批量导入最多支持 500 行")
      }
      let mut imported : Int32 = 0
      let mut skipped : Int32 = 0
      let errors : Array[SkuImportError] = []
      let mut row_num : Int32 = 1
      for r in rows {
        row_num += 1
        match r {
          Object(rm) => {
            let raw_code = json_str(rm, "skuCode", "")
            try {
              let safe_code = sanitize_import_cell("SKU编码", raw_code, max_len=60)
              let safe_name = sanitize_import_cell(
                "商品名称",
                json_str(rm, "name", ""),
                max_len=120,
              )
              let safe_spec = sanitize_import_cell(
                "规格型号",
                json_str(rm, "spec", ""),
                max_len=120,
              )
              let safe_cat = sanitize_import_cell(
                "分类",
                json_str(rm, "category", "未分类"),
                max_len=60,
              )
              let safe_unit = sanitize_import_cell(
                "单位",
                json_str(rm, "unit", "件"),
                max_len=20,
              )
              let safe_barcode = sanitize_import_cell(
                "条码",
                json_str(rm, "barcode", ""),
                max_len=64,
              )
              let safe_remark = sanitize_import_cell(
                "备注",
                json_str(rm, "remark", ""),
                max_len=300,
              )
              let id = "sku_" + @plugin_kit.random_hex(6)
              let _ = self.store.create_sku(id, {
                sku_code: safe_code,
                name: safe_name,
                spec: safe_spec,
                category: safe_cat,
                unit: safe_unit,
                min_stock: json_double(rm, "minStock", 0.0),
                max_stock: json_double(rm, "maxStock", 0.0),
                ref_purchase_price: json_double(rm, "refPurchasePrice", 0.0),
                ref_sale_price: json_double(rm, "refSalePrice", 0.0),
                barcode: safe_barcode,
                remark: safe_remark,
              })
              imported += 1
            } catch {
              e => {
                skipped += 1
                errors.push({
                  row: row_num,
                  sku_code: raw_code,
                  message: @plugin_kit.api_fail_message(e),
                })
              }
            }
          }
          _ => {
            skipped += 1
            errors.push({ row: row_num, sku_code: "", message: "无效行格式" })
          }
        }
      }
      let _ = self.refresh_low_stock_badges(extra_user_ids=[user.userid])
      let res : SkuImportResult = { imported, skipped, errors }
      @plugin_kit.send_json(conn, 200, res.to_json())
      return
    }

    // GET /api/skus/:id
    if segs.length() == 3 && segs[1] == "skus" && req.meth == @http.Get {
      drain_body(body_reader)
      let sid = segs[2]
      let sku = match self.store.get_sku(sid) {
        Some(s) => s
        None => raise @plugin_kit.NotFound("商品 SKU 不存在")
      }
      let ledger = self.store.list_ledger(sku_id=sid, limit=50)
      let data : Map[String, Json] = Map([])
      data["item"] = sku.to_json()
      data["ledger"] = Json::array(ledger.map(l => l.to_json()))
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // PUT /api/skus/:id
    if segs.length() == 3 && segs[1] == "skus" && req.meth == @http.Put {
      let sid = segs[2]
      let body = read_optional_json_object(body_reader)
      let updated = self.store.update_sku(sid, parse_save_sku(body))
      let _ = self.refresh_low_stock_badges(extra_user_ids=[user.userid])
      let data : Map[String, Json] = Map([])
      data["item"] = updated.to_json()
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // DELETE /api/skus/:id
    if segs.length() == 3 && segs[1] == "skus" && req.meth == @http.Delete {
      drain_body(body_reader)
      if !user.is_admin {
        raise @plugin_kit.Forbidden("仅仓库管理员可删除商品 SKU")
      }
      self.store.delete_sku(segs[2])
      let _ = self.refresh_low_stock_badges(extra_user_ids=[user.userid])
      let data : Map[String, Json] = Map([])
      data["ok"] = Json::boolean(true)
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // ---- Warehouses ----

    // GET /api/warehouses
    if segs.length() == 2 && segs[1] == "warehouses" && req.meth == @http.Get {
      drain_body(body_reader)
      let items = self.store.list_warehouses()
      let data : Map[String, Json] = Map([])
      data["items"] = Json::array(items.map(w => w.to_json()))
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // POST /api/warehouses
    if segs.length() == 2 && segs[1] == "warehouses" && req.meth == @http.Post {
      if !user.is_admin {
        drain_body(body_reader)
        raise @plugin_kit.Forbidden("仅仓库管理员可新建仓库")
      }
      let body = read_optional_json_object(body_reader)
      let id = "wh_" + @plugin_kit.random_hex(6)
      let created = self.store.create_warehouse(id, parse_save_warehouse(body))
      let data : Map[String, Json] = Map([])
      data["item"] = created.to_json()
      @plugin_kit.send_json(conn, 201, Json::object(data))
      return
    }

    // PUT /api/warehouses/:id
    if segs.length() == 3 && segs[1] == "warehouses" && req.meth == @http.Put {
      if !user.is_admin {
        drain_body(body_reader)
        raise @plugin_kit.Forbidden("仅仓库管理员可编辑仓库")
      }
      let body = read_optional_json_object(body_reader)
      let updated = self.store.update_warehouse(
        segs[2],
        parse_save_warehouse(body),
      )
      let data : Map[String, Json] = Map([])
      data["item"] = updated.to_json()
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // DELETE /api/warehouses/:id
    if segs.length() == 3 &&
      segs[1] == "warehouses" &&
      req.meth == @http.Delete {
      drain_body(body_reader)
      if !user.is_admin {
        raise @plugin_kit.Forbidden("仅仓库管理员可删除仓库")
      }
      self.store.delete_warehouse(segs[2])
      let data : Map[String, Json] = Map([])
      data["ok"] = Json::boolean(true)
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // ---- Stock Orders (Purchase In, Sale Out, Transfer, Stocktake) ----

    // GET /api/orders
    if segs.length() == 2 && segs[1] == "orders" && req.meth == @http.Get {
      drain_body(body_reader)
      let order_type = query.get("orderType").unwrap_or("all")
      let warehouse_id = query.get("warehouseId").unwrap_or("all")
      let keyword = query.get("keyword").unwrap_or("")
      let limit = match query.get("limit") {
        Some(s) => @string.parse_int(s) catch { _ => 200 }
        None => 200
      }
      let items = self.store.list_orders(
        order_type~,
        warehouse_id~,
        keyword~,
        limit~,
      )
      let data : Map[String, Json] = Map([])
      data["items"] = Json::array(items.map(o => o.to_json()))
      data["total"] = Json::number(items.length().to_double())
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // POST /api/orders
    if segs.length() == 2 && segs[1] == "orders" && req.meth == @http.Post {
      let body = read_optional_json_object(body_reader)
      let input = parse_create_order(body)
      let order_id = "ord_" + @plugin_kit.random_hex(6)
      let suffix = @plugin_kit.random_hex(2).to_upper()
      let prefix = order_type_prefix(input.order_type)
      let date_part = compact_date_str(normalize_biz_date(input.biz_date))
      let order_no = "\{prefix}-\{date_part}-\{suffix}"
      let created = self.store.create_order(order_id, order_no, input, user)
      let low_count = self.refresh_low_stock_badges(extra_user_ids=[user.userid])
      let data : Map[String, Json] = Map([])
      data["item"] = created.to_json()
      data["lowStockCount"] = Json::number(low_count.to_double())
      @plugin_kit.send_json(conn, 201, Json::object(data))
      return
    }

    // GET /api/orders/:id
    if segs.length() == 3 && segs[1] == "orders" && req.meth == @http.Get {
      drain_body(body_reader)
      let ord = match self.store.get_order(segs[2]) {
        Some(o) => o
        None => raise @plugin_kit.NotFound("库存单据不存在")
      }
      let data : Map[String, Json] = Map([])
      data["item"] = ord.to_json()
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // ---- Immutable Stock Ledger ----

    // GET /api/ledger
    if segs.length() == 2 && segs[1] == "ledger" && req.meth == @http.Get {
      drain_body(body_reader)
      let sku_id = query.get("skuId").unwrap_or("")
      let warehouse_id = query.get("warehouseId").unwrap_or("all")
      let order_type = query.get("orderType").unwrap_or("all")
      let keyword = query.get("keyword").unwrap_or("")
      let limit = match query.get("limit") {
        Some(s) => @string.parse_int(s) catch { _ => 300 }
        None => 300
      }
      let items = self.store.list_ledger(
        sku_id~,
        warehouse_id~,
        order_type~,
        keyword~,
        limit~,
      )
      let data : Map[String, Json] = Map([])
      data["items"] = Json::array(items.map(l => l.to_json()))
      data["total"] = Json::number(items.length().to_double())
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // ---- Partners (Suppliers & Customers) ----

    // GET /api/partners
    if segs.length() == 2 && segs[1] == "partners" && req.meth == @http.Get {
      drain_body(body_reader)
      let partner_type = query.get("partnerType").unwrap_or("all")
      let keyword = query.get("keyword").unwrap_or("")
      let items = self.store.list_partners(partner_type~, keyword~)
      let data : Map[String, Json] = Map([])
      data["items"] = Json::array(items.map(p => p.to_json()))
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // POST /api/partners
    if segs.length() == 2 && segs[1] == "partners" && req.meth == @http.Post {
      let body = read_optional_json_object(body_reader)
      let id = "ptn_" + @plugin_kit.random_hex(6)
      let created = self.store.create_partner(id, parse_save_partner(body))
      let data : Map[String, Json] = Map([])
      data["item"] = created.to_json()
      @plugin_kit.send_json(conn, 201, Json::object(data))
      return
    }

    // PUT /api/partners/:id
    if segs.length() == 3 && segs[1] == "partners" && req.meth == @http.Put {
      let body = read_optional_json_object(body_reader)
      let updated = self.store.update_partner(segs[2], parse_save_partner(body))
      let data : Map[String, Json] = Map([])
      data["item"] = updated.to_json()
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // DELETE /api/partners/:id
    if segs.length() == 3 &&
      segs[1] == "partners" &&
      req.meth == @http.Delete {
      drain_body(body_reader)
      if !user.is_admin {
        raise @plugin_kit.Forbidden("仅仓库管理员可删除往来单位")
      }
      self.store.delete_partner(segs[2])
      let data : Map[String, Json] = Map([])
      data["ok"] = Json::boolean(true)
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // ---- Settings & Low-Stock Alerts ----

    // GET /api/settings
    if segs.length() == 2 && segs[1] == "settings" && req.meth == @http.Get {
      drain_body(body_reader)
      let settings = self.store.get_app_settings(
        self.config.default_alert_dialog_id,
      )
      @plugin_kit.send_json(conn, 200, settings.to_json())
      return
    }

    // PUT /api/settings
    if segs.length() == 2 && segs[1] == "settings" && req.meth == @http.Put {
      if !user.is_admin {
        drain_body(body_reader)
        raise @plugin_kit.Forbidden("仅仓库管理员可修改预警群配置")
      }
      let body = read_optional_json_object(body_reader)
      let dialog_id = json_int(body, "alertDialogId", 0)
      let dialog_name = json_str(body, "alertDialogName", "")
      let saved = self.store.save_app_settings(dialog_id, dialog_name)
      @plugin_kit.send_json(conn, 200, saved.to_json())
      return
    }

    // POST /api/alerts/low-stock
    if segs.length() == 3 &&
      segs[1] == "alerts" &&
      segs[2] == "low-stock" &&
      req.meth == @http.Post {
      let body = read_optional_json_object(body_reader)
      let override_dialog_id = json_int(body, "dialogId", 0)
      let log = self.trigger_low_stock_alert(user, override_dialog_id~)
      let data : Map[String, Json] = Map([])
      data["log"] = log.to_json()
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // GET /api/alerts/logs
    if segs.length() == 3 &&
      segs[1] == "alerts" &&
      segs[2] == "logs" &&
      req.meth == @http.Get {
      drain_body(body_reader)
      let items = self.store.list_alert_logs()
      let data : Map[String, Json] = Map([])
      data["items"] = Json::array(items.map(l => l.to_json()))
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    // ---- 60s One-Time Export Short Link ----

    // POST /api/exports
    if segs.length() == 2 && segs[1] == "exports" && req.meth == @http.Post {
      let body = read_optional_json_object(
        body_reader,
        max_bytes=16 * 1024 * 1024,
      )
      let filename = @plugin_kit.sanitize_filename(
        json_str(body, "filename", "inventory-report.xlsx"),
        fallback="inventory-report.xlsx",
      )
      let content_b64 = json_str(body, "contentBase64", "")
      if content_b64 == "" {
        raise @plugin_kit.BadRequest("EMPTY_EXPORT", "导出内容不能为空")
      }
      let mime = json_str(
        body,
        "mime",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      )
      let token = self.downloads.create_base64(
        filename,
        content_b64,
        mime~,
        inline=false,
      )
      let data : Map[String, Json] = Map([])
      data["token"] = Json::string(token)
      data["url"] = Json::string("/apps/inventory/api/downloads/\{token}")
      data["filename"] = Json::string(filename)
      data["expiresInSec"] = Json::number(60.0)
      @plugin_kit.send_json(conn, 200, Json::object(data))
      return
    }

    drain_body(body_reader)
    send_err_code(conn, 404, "NOT_FOUND", "API endpoint not found")
  } catch {
    e => send_err(conn, @plugin_kit.to_api_fail(e))
  }
}

///|
/// Run the HTTP server loop bound to `srv`.
pub async fn AppState::serve(self : AppState, srv : @http.Server) -> Unit {
  srv.run_forever((req, body_reader, conn) => {
    self.handle_request(req, body_reader, conn)
  }) catch {
    e => println("[inventory] server stopped: \{e}")
  }
}

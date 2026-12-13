import {createOperations} from './operations.js';
import categories from './categories.json';
import {api} from './api.js';
import {initMotion, openDrawer, closeDrawer, closeAllDrawers, mountShelf, destroyShelf, reveal, animateCart, enterView, setHomeActive, closeSearch} from './motion.js';
import './styles/app.scss';
import './styles/motion.scss';
import './styles/categories.scss';

"use strict";

const $ = (id) => document.getElementById(id);
const state = {
  user: null, profile: null, cart: new Map(), order: null, customer: null, supplier: null,
  pages: {}, bookFilters: new URLSearchParams(), books: [], view: "home", detail: null, pendingView: null, authMode: "login", orderStatus: ""
};
const pageSize = 20;
const roles = { CUSTOMER: "顾客", STAFF: "店员", SUPPLIER: "供书商" };
const statuses = {
  OPEN: "待处理", PARTIAL: "部分发货", SHIPPED: "全部发货", CANCELLED: "已取消",
  READY: "已备货，待交运", DISPATCHED: "已交运", QUOTED: "已报价", CLOSED: "已结束",
  DEPOSIT: "收款入账", SHIPMENT_DEBIT: "发货扣款"
};
const code = (value) => encodeURIComponent(String(value));
const money = (value) => value == null ? "—" : Number(value).toLocaleString("zh-CN", {
  style: "currency", currency: "CNY"
});
const date = (value) => value ? String(value).replace("T", " ").slice(0, 19) : "—";
const key = (prefix) => prefix + "_" + crypto.randomUUID();
const nullable = (value) => value && value.trim() ? value.trim() : null;

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function showMessage(text, kind = "success", data = null) {
  const notice = $("notice");
  notice.textContent = text;
  notice.className = "toast-message " + kind;
  notice.hidden = false;
  clearTimeout(state.noticeTimer);
  if (kind !== "error") state.noticeTimer = setTimeout(() => { notice.hidden = true; }, 5500);
  if ($("auth-dialog").open) {
    $("auth-message").textContent = text;
    $("auth-message").className = kind;
  }
  if (data !== null) $("last-result").textContent = JSON.stringify({ operation: text, result: data }, null, 2);
}

async function perform(label, work, trigger) {
  if (trigger?.disabled) return;
  if (trigger) { trigger.disabled = true; trigger.setAttribute("aria-busy", "true"); }
  try {
    const result = await work();
    showMessage(label, "success", result ?? { success: true });
  } catch (error) {
    if (error.status === 401 && state.user) clearIdentity();
    const text = error.name === "TimeoutError" ? "请求超时，请核对结果，并沿用原业务编号重试。"
      : /[\u3400-\u9fff]/.test(error.message || "") ? error.message : "操作未完成，请检查网络及后端服务后重试。";
    showMessage(text, "error", error.result ?? { message: text });
  } finally {
    if (trigger) { trigger.disabled = false; trigger.removeAttribute("aria-busy"); }
  }
}

function bindForm(id, label, work) {
  $(id).addEventListener("submit", (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    perform(label, () => work(Object.fromEntries(new FormData(form)), form), event.submitter);
  });
}

function button(text, work, className = "small") {
  const node = element("button", text, className);
  node.type = "button";
  node.addEventListener("click", () => work(node));
  return node;
}

function action(text, label, work) {
  return button(text, (trigger) => perform(label, work, trigger));
}

function table(container, columns, rows, actions) {
  container.replaceChildren();
  if (!rows.length) {
    container.append(element("p", "暂无记录。", "empty"));
    return;
  }
  const wrap = element("div", null, "table-wrap");
  const grid = element("table");
  const head = element("tr");
  for (const [label] of columns) head.append(element("th", label));
  if (actions) head.append(element("th", "操作"));
  const thead = element("thead");
  thead.append(head);
  const tbody = element("tbody");
  for (const row of rows) {
    const tr = element("tr");
    for (const [, field] of columns) {
      const value = typeof field === "function" ? field(row) : row[field];
      const cell = element("td");
      if (value instanceof Node) cell.append(value);
      else cell.textContent = value ?? "—";
      tr.append(cell);
    }
    if (actions) {
      const cell = element("td");
      const group = element("div", null, "actions");
      for (const control of actions(row)) group.append(control);
      cell.append(group);
      tr.append(cell);
    }
    tbody.append(tr);
  }
  grid.append(thead, tbody);
  wrap.append(grid);
  container.append(wrap);
}

function pagination(container, name, count, loader) {
  const page = state.pages[name] || 0;
  const controls = element("div", null, "pagination");
  const previous = action("上一页", "列表已更新", async () => {
    state.pages[name] = page - 1;
    await loader();
  });
  const next = action("下一页", "列表已更新", async () => {
    state.pages[name] = page + 1;
    await loader();
  });
  previous.disabled = page === 0;
  next.disabled = count < pageSize;
  controls.append(previous, element("span", "第 " + (page + 1) + " 页"), next);
  container.append(controls);
}

async function listPage(name, path, targetId, columns, actions) {
  const separator = path.includes("?") ? "&" : "?";
  const rows = await api("GET", path + separator + "page=" + (state.pages[name] || 0) + "&size=" + pageSize);
  table($(targetId), columns, rows, actions);
  pagination($(targetId), name, rows.length, loaders[name]);
  return rows;
}

function facts(container, entries) {
  container.replaceChildren();
  container.classList.add("facts");
  for (const [label, value] of entries) {
    const item = element("div", null, "fact");
    item.append(element("span", label), element("strong", value ?? "—"));
    container.append(item);
  }
}

function applyRole() {
  const role = state.user?.role;
  document.querySelectorAll("[data-roles]").forEach(node => { node.hidden = !node.dataset.roles.split(",").includes(role); });
  $("session-label").textContent = state.user ? state.user.login_id + " · " + roles[role] : "";
  $("session-bar").hidden = !state.user;
  $("login-open").hidden = Boolean(state.user);
  $("account-open").hidden = !state.user;
  $("logout").hidden = !state.user;
  $("member-join").hidden = Boolean(state.user);
  $("member-welcome").hidden = !state.user;
  $("member-welcome").textContent = state.user ? "欢迎回来，" + state.user.login_id + "。让阅读继续。" : "";
}

function clearIdentity() {
  operations.reset();
  state.user = state.profile = state.order = state.customer = state.supplier = null;
  state.cart.clear();
  state.pages = {};
  for (const id of ["order-list", "order-detail", "customer-list", "account-summary", "account-entries",
    "inquiry-list", "supplier-list", "supplier-published", "catalog-list"]) $(id).replaceChildren();
  $("profile-form").reset();
  $("password-form").reset();
  $("order-address").value = "";
  $("order-detail-panel").hidden = $("shipment-panel").hidden = true;
  $("selected-customer").textContent = "请从列表选择一位客户。";
  $("supplier-update").reset();
  $("inquiry-id").value = "";
  applyRole();
  changeView("home", false);
  renderBooks();
  renderCart();
}

async function identity() {
  try { state.user = await api("GET", "/api/auth/me"); }
  catch (error) { if (error.status !== 401) throw error; state.user = null; }
  applyRole();
  if (state.user?.role === "CUSTOMER") await loadProfile();
}

const viewRoles = {
  "books-admin":["STAFF"],stock:["STAFF"],shortages:["STAFF"],purchases:["STAFF"],
  orders: ["CUSTOMER", "STAFF"], account: ["CUSTOMER", "STAFF", "SUPPLIER"],
  customers: ["STAFF"], inquiries: ["CUSTOMER", "STAFF"], suppliers: ["STAFF"], catalog: ["SUPPLIER"], checkout: ["CUSTOMER"]
};
const viewTitles = {"books-admin":"书目维护",stock:"库存与入库",shortages:"缺书管理",purchases:"采购与到货",home:"网上书店", books:"图书目录", detail:"图书详情", checkout:"购物车与订购", orders:"订单与发货", account:"我的账户", customers:"客户与信用", inquiries:"询价与报价", suppliers:"供书商管理", catalog:"我的供书目录"};
function changeView(name, load = true, history = true) {
  if (!viewTitles[name]) name = "home";
  if (viewRoles[name] && !viewRoles[name].includes(state.user?.role)) {
    if (!state.user) { state.pendingView = name; openAuth("login"); }
    else showMessage("当前账号不能访问这个页面，请使用对应身份的账号。", "error");
    return false;
  }
  state.view = name;
  document.querySelectorAll("[data-view]").forEach(section => { section.hidden = section.dataset.view !== name; });
  document.querySelectorAll("[data-view-button]").forEach(nav => {
    if (nav.dataset.viewButton === name) nav.setAttribute("aria-current", "page");
    else nav.removeAttribute("aria-current");
  });
  $("business-nav").hidden = !["orders","account","customers","inquiries","suppliers","catalog","books-admin","stock","shortages","purchases"].includes(name);
  document.title = (viewTitles[name] || "网上书店") + " · 阅享书店";
  closeDialogs();
  if (history) {
    const path = name === "books" ? "books" + (state.bookFilters.size ? "?" + state.bookFilters : "") : name;
    if (location.hash !== "#/" + path) window.history.pushState(null, "", "#/" + path);
  }
  document.querySelectorAll(".mega[open]").forEach(menu => menu.removeAttribute("open"));
  window.scrollTo({top:0, behavior:"instant"});
  enterView(document.querySelector(`[data-view="${name}"]`));
  setHomeActive(name === "home");
  if (load && loaders[name]) perform("页面已更新", loaders[name]);
  return true;
}

async function routeFromLocation() {
  const path = location.hash.slice(2) || "home";
  const [name, search = ""] = path.split("?");
  if (name.startsWith("book/")) {
    const no = decodeURIComponent(name.slice(5));
    if (!no || no.length > 32) throw new Error("书号格式不正确。");
    await showBook(no, false);
  } else if (name === "books") {
    state.bookFilters = new URLSearchParams(search);
    state.pages.books = 0;
    syncFilters();
    changeView("books", false, false);
    await loadBooks();
  } else if (changeView(name, false, false) && loaders[state.view]) await loaders[state.view]();
}

async function loadBooks() {
  const params = new URLSearchParams(state.bookFilters);
  params.set("page", state.pages.books || 0);
  params.set("size", pageSize);
  state.books = await api("GET", "/api/books?" + params);
  renderBooks();
}

function renderBooks() {
  if (!$("book-list")) return;
  renderBookGrid($("book-list"), state.books);
  pagination($("book-list"), "books", state.books.length, loadBooks);
  syncCategoryLinks();
  const page = state.pages.books || 0;
  $("results-label").textContent = state.books.length ? "第 " + (page * pageSize + 1) + "–" + (page * pageSize + state.books.length) + " 项" : "没有找到相关图书";
  $("catalog-heading").textContent = state.bookFilters.get("title") ? "搜索：" + state.bookFilters.get("title") : state.bookFilters.get("author") ? state.bookFilters.get("author") + " 的作品" : state.bookFilters.get("keyword") || "图书目录";
}

function priceMinor(value) {
  const match = String(value).match(/^(\d+)(?:\.(\d{1,2}))?$/);
  if (!match) throw new Error("图书价格格式不正确。");
  return BigInt(match[1]) * 100n + BigInt((match[2] || "").padEnd(2, "0"));
}
function minorMoney(value) {
  const whole = value / 100n;
  return "¥" + whole.toLocaleString("zh-CN") + "." + (value % 100n).toString().padStart(2, "0");
}
function cartAmount(discount = 0) {
  return [...state.cart.values()].reduce((sum, row) => {
    const unit = (priceMinor(row.price) * BigInt(100 - discount) + 50n) / 100n;
    return sum + unit * BigInt(row.quantity);
  }, 0n);
}
function quantityInput(row, callback) {
  const input = element("input", null, "cart-qty");
  input.type="number"; input.min="1"; input.max="1000000"; input.step="1"; input.value=row.quantity;
  input.setAttribute("aria-label", row.title + "订购数量");
  input.addEventListener("change", () => {
    if (!input.checkValidity()) { input.reportValidity(); input.value=row.quantity; return; }
    row.quantity=Number(input.value); callback();
  });
  return input;
}
function renderCart() {
  table($("cart"), [["图书", "title"], ["书号", "book_no"], ["定价", r => money(r.price)],
    ["数量", row => quantityInput(row, renderCart)]], [...state.cart.values()], row => [button("移除", () => {state.cart.delete(row.book_no);renderCart();})]);
  const root = $("mini-cart"); root.replaceChildren();
  let count=0;
  for (const row of state.cart.values()) {
    count += row.quantity;
    const item=element("div",null,"mini-cart-item");
    const cover=makeCover(row); item.append(cover);
    const text=element("div"); const title=element("h3");
    const link=element("a",row.title); link.href="#/book/"+code(row.book_no); title.append(link);
    text.append(title,element("p",money(row.price)));
    const actions=element("div",null,"mini-actions");
    actions.append(quantityInput(row,renderCart),button("移除",()=>{state.cart.delete(row.book_no);renderCart();},"text-button"));
    text.append(actions);item.append(text);root.append(item);
  }
  if (!count) root.append(element("p","购物车还空着，去书架上找一本好书吧。","empty"));
  $("cart-count").textContent=count;
  $("drawer-cart-count").textContent="("+count+")";
  $("cart-open").setAttribute("aria-label","购物车，"+count+" 本");
  $("cart-subtotal").textContent=minorMoney(cartAmount());
  $("checkout-open").disabled=!count || Boolean(state.user && state.user.role!=="CUSTOMER");
  $("order-create").querySelector('button[type="submit"]').disabled=!count;
  $("cart-discount-note").textContent=state.profile ? "按当前信用等级预计成交："+minorMoney(cartAmount(Number(state.profile.discount_percent)))+"。最终金额以提交订单后为准。" : "登录后按你的信用等级计算成交折扣。";
}

async function loadProfile() {
  state.profile = await api("GET", "/api/me/profile");
  const data = state.profile;
  const form = $("profile-form");
  form.elements.name.value = data.customer_name;
  form.elements.address.value = data.address;
  form.elements.email.value = data.email || "";
  if (!$("order-address").value) $("order-address").value = data.address;
  facts($("account-summary"), [["客户编号", data.customer_id], ["余额", money(data.balance)],
    ["信用等级", data.grade_no + " 级"], ["折扣", data.discount_percent + "%"],
    ["透支额度", data.overdraft_mode === "UNLIMITED" ? "不限额" : data.overdraft_mode === "NONE" ? "不允许透支" : money(data.credit_limit)]]);
  renderCart();
  return data;
}

async function loadAccount() {
  if (state.user.role === "CUSTOMER") { await loadProfile(); await loadEntries(); }
  else facts($("account-summary"), [["登录账号",state.user.login_id],["身份",roles[state.user.role]]]);
}
async function loadEntries() {
  return listPage("entries", "/api/me/account-entries", "account-entries", [
    ["时间", (r) => date(r.occurred_at)], ["类型", (r) => statuses[r.entry_type]],
    ["变动金额", (r) => money(r.amount_delta)], ["余额", (r) => money(r.balance_after)],
    ["业务号", "business_event_no"]
  ]);
}

async function loadOrders() {
  return listPage("orders", state.user.role === "STAFF" ? "/api/staff/orders" + (state.orderStatus ? "?status="+code(state.orderStatus) : "") : "/api/me/orders",
    "order-list", [["订单号", "order_id"], ["客户编号", "customer_id"], ["下单时间", (r) => date(r.ordered_at)],
      ["金额", (r) => money(r.amount)], ["状态", (r) => statusBadge(r.status)]],
    (row) => [action("查看订单", "订单详情已加载", () => loadOrder(row.order_id))]);
}

async function loadOrder(id) {
  const staff = state.user.role === "STAFF";
  state.order = await api("GET", (staff ? "/api/staff/orders/" : "/api/me/orders/") + code(id));
  const data = state.order;
  const root = $("order-detail");
  root.replaceChildren();
  const summary = element("div", null, "facts");
  facts(summary, [["订单号", id], ["状态", statuses[data.order.status]], ["金额", money(data.order.amount)],
    ["下单时折扣", data.order.discount_percent + "%"], ["收货地址", data.order.shipping_address]]);
  root.append(summary, element("h3", "订购明细"));
  const items = element("div");
  table(items, [["书号", "book_no"], ["书名", "title"], ["订购数量", "ordered_qty"],
    ["成交单价", (r) => money(r.sale_unit_price)]], data.items);
  root.append(items, element("h3", "发货批次"));
  if (!data.shipments.length) root.append(element("p", "暂未开始备货。", "muted"));
  for (const shipment of data.shipments) {
    const batch = element("div", null, "shipment");
    batch.append(element("strong", "第 " + shipment.shipment_no + " 批 · " + statuses[shipment.status]),
      element("p", "扣款 " + money(shipment.amount) + " · 备货时间 " + date(shipment.prepared_at), "muted"));
    const contents = data.shipmentItems.filter((item) => item.shipment_no === shipment.shipment_no)
      .map((item) => item.book_no + " × " + item.quantity).join("，");
    batch.append(element("p", contents), element("p", "运单号：" + (shipment.tracking_no || "—")));
    if (staff && shipment.status === "READY") {
      const controls = element("div", null, "actions");
      const tracking = element("input");
      tracking.placeholder = "运单号（可选）"; tracking.maxLength = 100;
      tracking.setAttribute("aria-label", "第 " + shipment.shipment_no + " 批运单号");
      controls.append(tracking, action("确认交运", "交运已确认", async () => {
        const result = await api("POST", "/api/staff/orders/" + code(id) + "/shipments/" + shipment.shipment_no + "/dispatch", {
          trackingNo: nullable(tracking.value)
        });
        await loadOrder(id);
        await loadOrders();
        return result;
      }));
      batch.append(controls);
    }
    root.append(batch);
  }
  if (!staff && !data.shipments.length && data.order.status === "OPEN") {
    root.append(action("取消订单", "订单已取消", async () => {
      await api("POST", "/api/me/orders/" + code(id) + "/cancel");
      await loadOrder(id);
      await loadOrders();
    }));
  }
  $("order-detail-panel").hidden = false;
  $("shipment-panel").hidden = !staff || ["CANCELLED", "SHIPPED"].includes(data.order.status);
  $("shipment-request").value = key("ship");
  if (staff) {
    table($("shipment-lines"), [["书号", "book_no"], ["书名", "title"], ["剩余待备货", (row) => remaining(row)],
      ["本批数量", (row) => {
        const input = element("input", null, "ship-qty");
        input.type = "number"; input.min = "0"; input.max = remaining(row); input.step = "1"; input.value = "0";
        input.dataset.bookNo = row.book_no;
        input.setAttribute("aria-label", row.book_no + "本批数量");
        input.disabled = remaining(row) <= 0;
        return input;
      }]], data.items);
  }
  return data;
}

function remaining(row) {
  return row.ordered_qty - state.order.shipmentItems.filter((item) => item.book_no === row.book_no)
    .reduce((sum, item) => sum + item.quantity, 0);
}

async function loadCustomers() {
  return listPage("customers", "/api/staff/customers", "customer-list", [
    ["客户编号", "customer_id"], ["登录账号", "login_id"], ["名称", "customer_name"],
    ["余额", (r) => money(r.balance)], ["信用等级", "grade_no"], ["额度", (r) => money(r.credit_limit)]
  ], (row) => [button("管理", () => {
    state.customer = row;
    $("selected-customer").textContent = "正在管理客户 #" + row.customer_id + " · " + row.customer_name;
    $("credit-grade").value = row.grade_no;
    updateLimit();
    $("credit-limit").value = row.credit_limit ?? "";
    $("deposit-form").elements.receiptNo.value = key("receipt");
    showMessage("已选择客户 " + row.customer_name);
  })]);
}

function updateLimit() {
  const limited = ["3", "4"].includes($("credit-grade").value);
  $("credit-limit").disabled = !limited;
  $("credit-limit").required = limited;
  if (!limited) $("credit-limit").value = "";
}

async function loadInquiries() {
  const staff = state.user.role === "STAFF";
  return listPage("inquiries", staff ? "/api/staff/inquiries" : "/api/me/inquiries", "inquiry-list", [
    ["编号", "inquiry_id"], ["书号", "requested_book_no"], ["书名", "requested_title"], ["数量", "requested_qty"],
    ["状态", (r) => statuses[r.status]], ["报价", (r) => money(r.quoted_unit_price)], ["答复", "reply_text"]
  ], staff ? (row) => row.status === "OPEN" ? [button("答复", () => {
    $("inquiry-id").value = row.inquiry_id;
    $("inquiry-reply").elements.text.focus();
    showMessage("已选择询价 #" + row.inquiry_id);
  })] : [] : undefined);
}

async function loadSuppliers() {
  return listPage("suppliers", "/api/staff/suppliers", "supplier-list", [
    ["编号", "supplier_id"], ["名称", "supplier_name"], ["联系方式", "contact_info"]
  ], (row) => [action("管理目录", "供书商目录已加载", async () => {
    state.supplier = row;
    const form = $("supplier-update");
    form.elements.id.value = row.supplier_id;
    form.elements.name.value = row.supplier_name;
    form.elements.contactInfo.value = row.contact_info || "";
    state.pages.published = 0;
    return loadPublished();
  })]);
}

const catalogColumns = [
  ["供应商书号", "supplier_book_no"], ["书店书号", "local_book_no"], ["书名", "title"],
  ["出版社", "publisher_name"], ["供货单价", (r) => money(r.offer_price)], ["可供数量", "available_qty"]
];

async function loadPublished() {
  if (!state.supplier) throw new Error("请先选择供书商。");
  $("supplier-catalog-title").textContent = state.supplier.supplier_name + " · 已发布目录";
  return listPage("published", "/api/staff/suppliers/" + state.supplier.supplier_id + "/catalog",
    "supplier-published", catalogColumns, (row) => [button("匹配", () => {
      $("supplier-match").elements.supplierBookNo.value = row.supplier_book_no;
      $("supplier-match").elements.bookNo.value = row.local_book_no || "";
      $("supplier-match").elements.bookNo.focus();
    })]);
}

async function loadCatalog() {
  return listPage("catalog", "/api/supplier/catalog", "catalog-list",
    [...catalogColumns, ["发布状态", (r) => r.is_published ? "已发布" : "已撤下"]],
    (row) => [button("编辑", () => {
      const form = $("catalog-form");
      form.elements.supplierBookNo.value = row.supplier_book_no;
      form.elements.title.value = row.title;
      form.elements.publisherName.value = row.publisher_name || "";
      form.elements.offerPrice.value = row.offer_price ?? "";
      form.elements.availableQty.value = row.available_qty ?? "";
      form.elements.published.checked = Boolean(row.is_published);
      form.elements.title.focus();
    })]);
}

const operations=createOperations({api,state,element,button,action,table,pagination,bindForm,perform,money,date,key,changeView});
const loaders = {
  ...operations.loaders,
  books: loadBooks, orders: loadOrders, account: loadAccount, entries: loadEntries,
  customers: loadCustomers, inquiries: loadInquiries, suppliers: loadSuppliers,
  catalog: loadCatalog, published: loadPublished
};

document.querySelectorAll("[data-view-button]").forEach(node => {
  node.addEventListener("click", () => changeView(node.dataset.viewButton));
});
document.querySelectorAll("[data-close-dialog]").forEach(node => node.addEventListener("click", () => closeDrawer($(node.dataset.closeDialog))));
$("login-open").addEventListener("click", () => openAuth("login"));
$("logout").addEventListener("click", event => perform("已退出登录", async () => {
  await api("POST", "/api/auth/logout"); clearIdentity(); await loadHome();
}, event.currentTarget));

for (const [id, view] of [
  ["orders-refresh", "orders"], ["account-refresh", "account"], ["customers-refresh", "customers"],
  ["inquiries-refresh", "inquiries"], ["suppliers-refresh", "suppliers"], ["catalog-refresh", "catalog"]
]) $(id).addEventListener("click", (event) => perform("数据已刷新", loaders[view], event.currentTarget));

bindForm("login-form", "登录成功", async (data, form) => {
  await api("POST", "/api/auth/login", data, true);
  const cart = new Map(state.cart), pending = state.pendingView;
  form.reset(); closeDrawer($("auth-dialog"), true); clearIdentity(); state.cart=cart;
  await identity(); renderCart(); state.pendingView=null;
  if (pending && viewRoles[pending]?.includes(state.user.role)) {changeView(pending,false);await loaders[pending]?.();}
  else {changeView("home",false);await loadHome();}
  return {login:state.user.login_id,role:state.user.role};
});

bindForm("register-form", "注册成功，请使用新账号登录", async (data, form) => {
  data.email = nullable(data.email);
  const result = await api("POST", "/api/auth/register", data);
  openAuth("login");
  $("login-form").elements.username.value = data.loginId;
  form.reset();
  $("login-form").elements.password.focus();
  return result;
});
bindForm("book-search", "查询完成", async (data) => {
  const params = new URLSearchParams();
  for (const [name, value] of Object.entries(data)) if (value && name !== "fuzzy") params.set(name, value.trim());
  params.set("fuzzy", data.fuzzy === "on");
  state.bookFilters = params;
  state.pages.books = 0;
  window.history.replaceState(null,"","#/books?"+params);
  await loadBooks();
});
$("book-search").addEventListener("reset", () => {
  state.bookFilters = new URLSearchParams();
  state.pages.books = 0;
  window.history.replaceState(null,"","#/books");
  perform("查询条件已清空", loadBooks);
});
bindForm("order-create", "订单已提交，可在订单列表查看", async (data) => {
  if (!state.cart.size) throw new Error("请先从目录加入订购图书。");
  const result = await api("POST", "/api/me/orders", {
    ...data, items: [...state.cart.values()].map((row) => ({ bookNo: row.book_no, quantity: row.quantity }))
  });
  state.cart.clear();
  renderCart();
  $("order-request").value = key("order");
  changeView("orders", false);
  state.pages.orders = 0;
  await loadOrders();
  await loadOrder(result.orderId);
  return result;
});
bindForm("profile-form", "个人资料已更新", async (data) => {
  await api("PUT", "/api/me/profile", { ...data, email: nullable(data.email) });
  return loadProfile();
});
bindForm("password-form", "密码已修改，请重新登录", async (data, form) => {
  await api("PUT", "/api/auth/password", data);
  form.reset();
  clearIdentity();
});
bindForm("shipment-create", "本批备货成功", async (data) => {
  if (!state.order) throw new Error("请先选择订单。");
  const items = [...$("shipment-lines").querySelectorAll("input[data-book-no]")]
    .filter((input) => !input.disabled && Number(input.value) > 0)
    .map((input) => ({ bookNo: input.dataset.bookNo, quantity: Number(input.value) }));
  if (!items.length) throw new Error("本批至少需要一项正数的备货数量。");
  if (items.some((item) => !Number.isInteger(item.quantity))) throw new Error("备货数量需要是整数。");
  const id = state.order.order.order_id;
  const result = await api("POST", "/api/staff/orders/" + code(id) + "/shipments", { requestNo: data.requestNo, items });
  await loadOrder(id);
  await loadOrders();
  return result;
});
bindForm("deposit-form", "款项已入账", async (data) => {
  if (!state.customer) throw new Error("请先选择客户。");
  const result = await api("POST", "/api/staff/customers/" + state.customer.customer_id + "/deposits", data);
  await loadCustomers();
  return result;
});
$("credit-grade").addEventListener("change", updateLimit);
bindForm("credit-form", "信用设置已更新", async (data) => {
  if (!state.customer) throw new Error("请先选择客户。");
  const body = { gradeNo: Number(data.gradeNo) };
  if ([3, 4].includes(body.gradeNo)) body.creditLimit = data.creditLimit;
  await api("PUT", "/api/staff/customers/" + state.customer.customer_id + "/credit", body);
  await loadCustomers();
});
bindForm("inquiry-create", "询价已提交", async (data, form) => {
  const result = await api("POST", "/api/me/inquiries", {
    bookNo: nullable(data.bookNo), title: nullable(data.title), quantity: Number(data.quantity)
  });
  form.reset();
  state.pages.inquiries = 0;
  await loadInquiries();
  return result;
});
bindForm("inquiry-reply", "答复已保存", async (data, form) => {
  await api("PUT", "/api/staff/inquiries/" + code(data.id) + "/reply", {
    text: data.text, unitPrice: data.unitPrice === "" ? null : data.unitPrice
  });
  form.reset();
  await loadInquiries();
});
bindForm("supplier-create", "供书商账号已创建", async (data, form) => {
  const result = await api("POST", "/api/staff/suppliers", { ...data, contactInfo: nullable(data.contactInfo) });
  form.reset();
  await loadSuppliers();
  return result;
});
bindForm("supplier-update", "供书商资料已更新", async (data) => {
  await api("PUT", "/api/staff/suppliers/" + code(data.id), {
    name: data.name, contactInfo: nullable(data.contactInfo)
  });
  if (state.supplier) state.supplier.supplier_name = data.name;
  await loadSuppliers();
});
bindForm("supplier-match", "供书目录已匹配", async (data) => {
  if (!state.supplier) throw new Error("请先选择供书商。");
  await api("PUT", "/api/staff/suppliers/" + state.supplier.supplier_id + "/catalog/" +
    code(data.supplierBookNo) + "/match", { bookNo: data.bookNo });
  await loadPublished();
});
bindForm("catalog-form", "供书目录已保存", async (data) => {
  const result = await api("PUT", "/api/supplier/catalog/" + code(data.supplierBookNo), {
    title: data.title, publisherName: nullable(data.publisherName),
    offerPrice: data.offerPrice === "" ? null : data.offerPrice,
    availableQty: data.availableQty === "" ? null : Number(data.availableQty),
    published: data.published === "on"
  });
  await loadCatalog();
  return result;
});


const authorCache = new Map();
const coverColors = [["#e4e0d9","#242622"],["#b6cbb8","#243d31"],["#bd452f","#fff4dc"],["#334d76","#fff8dd"],["#e5b65d","#382c1c"],["#afbacd","#222a3f"],["#e6b7b7","#4c2b2a"]];
function coverFallback(row) {
  const cover=element("div",null,"type-cover");
  const hash=[...row.book_no].reduce((sum,c)=>sum+c.charCodeAt(0),0);
  const [background,color]=coverColors[hash%coverColors.length];
  cover.style.setProperty("--cover-color",background);cover.style.setProperty("--cover-ink",color);
  cover.append(element("span",row.publisher_name || "阅享书店","cover-publisher"),element("strong",row.title),element("span","封面暂缺 · 国际标准书号 "+row.book_no,"cover-note"));
  return cover;
}
function makeCover(row) {
  const slot=element("div",null,"cover-slot");
  if (row.cover_url) {
    try {
      const url=new URL(row.cover_url,location.origin);
      if (!["https:","http:"].includes(url.protocol)) throw new Error("Unsupported image URL");
      const img=element("img");img.src=url.href;img.alt=row.title+"封面";img.loading="lazy";
      img.addEventListener("error",()=>slot.replaceChildren(coverFallback(row)),{once:true});slot.append(img);
    } catch {slot.append(coverFallback(row));}
  } else slot.append(coverFallback(row));
  return slot;
}
function stockText(row) {return row.stock_qty>0 ? "有库存 · "+row.stock_qty+(row.book_type==="SET"?" 套":" 册") : "暂时缺货，可先订购";}
function addToCart(row,quantity=1,trigger=null) {
  if(state.user && state.user.role!=="CUSTOMER") {showMessage("请使用顾客账号订购图书。","error");return;}
  const current=state.cart.get(row.book_no);
  if(!Number.isInteger(quantity)||quantity<1||quantity>1000000||(current?.quantity||0)+quantity>1000000) {showMessage("每种图书的数量应为 1～1000000 的整数。","error");return;}
  if(!current && state.cart.size>=100) {showMessage("一张订单最多订购 100 种图书。","error");return;}
  state.cart.set(row.book_no,{...row,quantity:(current?.quantity||0)+quantity});renderCart();
  animateCart(trigger);
  openDialog("cart-dialog");
}
function renderBookGrid(container,rows) {
  destroyShelf(container);
  container.replaceChildren();
  const grid=element("div",null,"book-grid");
  if (!rows.length) {
    grid.append(element("p","没有找到相关图书。可以调整搜索条件，或登记询价。","empty"));
    grid.append(button("登记询价",()=>changeView("inquiries"),"pill-link"));
  }
  for (const row of rows) {
    const card=element("article",null,"book-card");card.dataset.bookNo=row.book_no;
    const coverLink=element("a",null,"cover-link");coverLink.href="#/book/"+code(row.book_no);coverLink.setAttribute("aria-label","查看 "+row.title);coverLink.append(makeCover(row));
    const meta=element("div",null,"product-meta");const h=element("h3");const link=element("a",row.title);link.href=coverLink.href;h.append(link);
    const author=element("p",row.publisher_name,"product-author");meta.append(h,author);
    if(row.category_name)meta.prepend(element("span",row.category_name,"product-category"));
    if (!authorCache.has(row.book_no)) authorCache.set(row.book_no,api("GET","/api/books/"+code(row.book_no)).then(d=>d.authors.map(a=>a.author_name).join("、")).catch(()=>{authorCache.delete(row.book_no);return row.publisher_name;}));
    authorCache.get(row.book_no).then(text=>{if(author.isConnected) author.textContent=text;});
    const add=button("加入购物车",(trigger)=>addToCart(row,1,trigger),"add-cart");
    if (state.user && state.user.role!=="CUSTOMER") {add.disabled=true;add.textContent="顾客账号可订购";}
    card.append(coverLink,meta,element("p",money(row.price),"product-price"),add,element("span",stockText(row),"stock-label"+(row.stock_qty===0?" none":row.stock_qty<5?" low":"")));
    grid.append(card);
  }
  container.append(grid);
  if (rows.length && container.classList.contains("shelf-books")) mountShelf(container);
  reveal(container);
}
function categoryQuery(name, size=6) {
  return "/api/books?"+new URLSearchParams({keyword:name,fuzzy:"false",size});
}
function renderCategoryLinks() {
  document.querySelectorAll("[data-category-links]").forEach(container=>{
    const links=categories.map(category=>{
      const link=element("a",category.name);
      link.href="#/books?keyword="+code(category.name)+"&fuzzy=false";
      link.dataset.categoryName=category.name;link.title=category.description;
      if(container.classList.contains("category-grid"))link.append(element("span",category.description,"category-description"));
      return link;
    });
    if(container.dataset.categoryLinks==="sidebar"){
      const all=element("a","全部图书");all.href="#/books";all.dataset.categoryName="";links.unshift(all);
    }
    container.replaceChildren(...links);
  });
}
function syncCategoryLinks() {
  const selected=state.bookFilters.get("keyword")||"";
  document.querySelectorAll("[data-category-name]").forEach(link=>{
    if(link.dataset.categoryName===selected)link.setAttribute("aria-current","page");
    else link.removeAttribute("aria-current");
  });
}
async function loadDiverseShelf() {
  const rows=await Promise.all(categories.map(async category=>{
    const [book]=await api("GET",categoryQuery(category.name,1));
    return book ? {...book,category_name:category.name} : null;
  }));
  renderBookGrid($("home-books"),rows.filter(Boolean));
}
async function loadHome() {
  const shelves=[["home-fiction","文学小说"],["home-history","历史文化"],["home-science","科学科普"],["home-computing","计算机技术"],["home-business","经济管理"]];
  await Promise.all([loadDiverseShelf(),...shelves.map(async([id,category])=>{
    renderBookGrid($(id),await api("GET",categoryQuery(category)));
  })]);
}
async function showBook(no,history=true) {
  const data=await api("GET","/api/books/"+code(no));state.detail=data;
  const row=data.book,root=$("book-detail");root.replaceChildren();
  const crumb=element("div",null,"detail-breadcrumb");const home=element("a","首页");home.href="#/home";const books=element("a","图书");books.href="#/books";crumb.append(home," / ",books," / ",row.title);root.append(crumb);
  const layout=element("div",null,"detail-layout"),cover=element("div",null,"detail-cover");cover.append(makeCover(row));layout.append(cover);
  const content=element("div",null,"detail-main");content.append(element("div",row.book_type==="SET"?"套装图书":"单册图书","eyebrow"),element("h1",row.title));
  const authors=element("div",null,"detail-author");
  data.authors.forEach((a,i)=>{if(i)authors.append("、");const link=element("a",a.author_name);link.href="#/books?author="+code(a.author_name);authors.append(link);});content.append(authors,element("p",money(row.price),"detail-price"));
  const control=element("div",null,"quantity-control"),quantity=element("input");quantity.type="number";quantity.min="1";quantity.max="1000000";quantity.step="1";quantity.value="1";quantity.setAttribute("aria-label","订购数量");
  control.append(button("−",()=>{quantity.value=Math.max(1,Number(quantity.value||1)-1);},"qty-minus"),quantity,button("+",()=>{quantity.value=Math.min(1000000,Number(quantity.value||1)+1);},"qty-plus"));
  const add=button("加入购物车",(trigger)=>{if(quantity.reportValidity())addToCart(row,Number(quantity.value),trigger);},"primary");
  if(state.user && state.user.role!=="CUSTOMER") {add.disabled=true;add.textContent="请使用顾客账号订购";}
  content.append(control,add);layout.append(content);
  const availability=element("aside",null,"detail-availability");availability.append(element("h3","库存情况"),element("p",stockText(row),"stock-label"+(row.stock_qty===0?" none":"")),element("h3","订购与发货"),element("p","按客户信用等级计算折扣。库存不足时可以先订购，实际发货由书店处理。"),element("h3","需要进一步了解？"),button("登记询价",()=>changeView("inquiries"),"text-button"));layout.append(availability);root.append(layout);
  const info=element("section",null,"detail-tabs");info.append(element("h2","图书信息"));const dl=element("dl",null,"detail-facts");
  for(const [label,value] of [["国际标准书号",row.book_no],["出版社",row.publisher_name],["定价",money(row.price)],["类型",row.book_type==="SET"?"套书，按整套订购":"单册图书"]]){const item=element("div");item.append(element("dt",label),element("dd",value));dl.append(item);}info.append(dl);
  if(data.keywords.length){info.append(element("h3","关键词"));for(const word of data.keywords){const a=element("a",word,"keyword-link");a.href="#/books?keyword="+code(word)+"&fuzzy=true";info.append(a);}}
  if(data.volumes.length){info.append(element("h3","套书组成"));const list=element("ol",null,"detail-volumes");for(const volume of data.volumes)list.append(element("li",volume.volume_title));info.append(list);}
  if(row.contents){info.append(element("h3","本书目录"),element("pre",row.contents));}root.append(info);
  changeView("detail",false,false);document.title=row.title+" · 阅享书店";
  if(history)window.history.pushState(null,"","#/book/"+code(no));
}
function closeDialogs() {closeAllDrawers();}
function openDialog(id) {openDrawer($(id));}
function openAuth(mode="login") {
  state.authMode=mode;const register=mode==="register";
  $("login-form").hidden=register;$("register-form").hidden=!register;
  $("auth-heading").textContent=register?"注册阅享书店":"登录阅享书店";
  $("auth-illustration").src="/assets/readings/"+(register?"register-zh.svg":"login-zh.svg");
  $("auth-switch-description").textContent=register?"已经有账号？":"还没有账号？";
  $("auth-switch").textContent=register?"登录账号":"免费注册";
  $("auth-message").className="";$("auth-message").textContent=register?"密码至少 12 个字符；资料可在注册后维护。":"使用你的顾客、店员或供书商账号登录。";
  if(!$("auth-dialog").open || $("auth-dialog").dataset.motion==="closing")openDialog("auth-dialog");
}
function syncFilters() {
  const form=$("book-search");
  for(const input of form.elements){if(input.type==="checkbox")input.checked=input.defaultChecked;else if(input.tagName==="SELECT")input.selectedIndex=0;else if(input.tagName==="INPUT")input.value=input.defaultValue;}
  form.elements.fuzzy.checked=!state.bookFilters.size || state.bookFilters.get("fuzzy")==="true";
  for(const [name,value] of state.bookFilters){const input=form.elements.namedItem(name);if(input){if(input.type==="checkbox")input.checked=value==="true";else input.value=value;}}
}
function submitQuick(data) {
  const query=data.query.trim();if(!query)throw new Error("请输入搜索内容。");
  const params=new URLSearchParams();const mode=/^(?:978|979)\d{10}$/.test(query.replaceAll("-",""))?"bookNo":data.mode;
  params.set(mode,mode==="bookNo"?query.replaceAll("-",""):query);params.set("fuzzy",mode!=="bookNo");
  closeSearch();
  location.hash="/books?"+params;
}
function statusBadge(status) {const badge=element("span",statuses[status]||"未知状态","status-badge");badge.dataset.status=status;return badge;}
loaders.home=loadHome;loaders.checkout=async()=>renderCart();
document.querySelectorAll("[data-auth-mode]").forEach(node=>node.addEventListener("click",()=>openAuth(node.dataset.authMode)));
$("auth-switch").addEventListener("click",()=>openAuth(state.authMode==="login"?"register":"login"));
$("cart-open").addEventListener("click",()=>openDialog("cart-dialog"));
document.querySelectorAll("[data-open-cart]").forEach(node=>node.addEventListener("click",()=>openDialog("cart-dialog")));
$("cart-continue").addEventListener("click",()=>closeDrawer($("cart-dialog")));
$("checkout-open").addEventListener("click",()=>changeView("checkout"));
$("menu-open").addEventListener("click",()=>openDialog("menu-dialog"));
$("workspace-open").addEventListener("click",()=>changeView(state.user?.role==="STAFF"?"orders":state.user?.role==="SUPPLIER"?"catalog":"account"));
$("account-open").addEventListener("click",()=>changeView("account"));
bindForm("quick-search","查询完成",submitQuick);bindForm("footer-search-form","查询完成",submitQuick);
$("filters-clear").addEventListener("click",()=>$("book-search").reset());
document.querySelectorAll("dialog").forEach(dialog=>dialog.addEventListener("click",event=>{if(event.target!==dialog)return;const r=dialog.getBoundingClientRect();if(event.clientX<r.left||event.clientX>r.right||event.clientY<r.top||event.clientY>r.bottom)closeDrawer(dialog);}));
document.addEventListener("click",event=>{const link=event.target.closest('a[href^="#/"]');if(link){closeDialogs();document.querySelectorAll(".mega[open]").forEach(menu=>menu.removeAttribute("open"));}});
window.addEventListener("hashchange",()=>perform("页面已更新",routeFromLocation));
renderCategoryLinks();
initMotion();
const filterPanels=[$("filter-disclosure"),$("category-disclosure")],mobileFilters=window.matchMedia("(max-width: 742px)");
filterPanels.forEach(panel=>{panel.open=!mobileFilters.matches;});
mobileFilters.addEventListener("change",event=>filterPanels.forEach(panel=>{panel.open=!event.matches;}));
const orderFilters=element("div",null,"order-filters");orderFilters.dataset.roles="STAFF";orderFilters.hidden=true;
const orderSelect=element("select");orderSelect.setAttribute("aria-label","筛选订单状态");
for(const [value,text] of [["","全部状态"],["OPEN","待处理"],["PARTIAL","部分发货"],["SHIPPED","全部发货"],["CANCELLED","已取消"]]){const option=element("option",text);option.value=value;orderSelect.append(option);}
orderSelect.addEventListener("change",()=>{state.orderStatus=orderSelect.value;state.pages.orders=0;perform("订单已筛选",loadOrders);});orderFilters.append(orderSelect);$("orders-refresh").before(orderFilters);
$("order-request").value=key("order");renderCart();
perform("欢迎来到 阅享书店",async()=>{
  if(location.protocol==="file:")throw new Error("请通过前端服务打开页面。");
  await identity();await routeFromLocation();
});

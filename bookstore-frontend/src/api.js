const apiOrigin = __API_BASE_URL__;
const apiUrl = (path) => apiOrigin + path;

export async function readResponse(response, path) {
  const text = await response.text();
  let data = text;
  if (text) {
    try { data = JSON.parse(text); } catch { /* 服务也可能返回空白或文本错误。 */ }
  }
  if (!response.ok) {
    const fallback = {
      400: "输入有误，请检查必填项、数量和金额。",
      401: path === "/api/auth/login" ? "账号或密码不正确。" : "请先登录，或重新登录后重试。",
      403: "没有操作权限，或会话已失效。请刷新页面后重试。",
      404: "没有找到对应记录。", 409: "当前业务状态不允许执行此操作。"
    };
    const serverMessage = data?.detail || data?.message;
    const message = typeof serverMessage === "string" && /[\u3400-\u9fff]/.test(serverMessage)
      ? serverMessage : fallback[response.status] || "服务请求失败，请稍后重试。";
    const error = new Error(message);
    error.status = response.status;
    error.result = { status: response.status, response: data };
    throw error;
  }
  return data || null;
}

export async function api(method, path, body = undefined, asForm = false) {
  const headers = {};
  if (method !== "GET") {
    const csrfResponse = await fetch(apiUrl("/api/auth/csrf"), {
      credentials: "include", signal: AbortSignal.timeout(15000)
    });
    const csrf = await readResponse(csrfResponse, "/api/auth/csrf");
    headers[csrf.headerName] = csrf.token;
  }
  let payload;
  if (body !== undefined) {
    headers["Content-Type"] = asForm ? "application/x-www-form-urlencoded" : "application/json";
    payload = asForm ? new URLSearchParams(body).toString() : JSON.stringify(body);
  }
  const response = await fetch(apiUrl(path), {
    method, headers, body: payload, credentials: "include", signal: AbortSignal.timeout(15000)
  });
  return readResponse(response, path);
}


# 阅享书店独立前端

中文界面，对接旁边 `bookstore-backend` 的现有 REST API。前端和 Java 服务分别构建、分别部署；MySQL 仍由 Java 访问。

## 技术与交互

核对 Readings 公开加载的 [主脚本](https://www.readings.com.au/assets/main__core.30f2791d.js) 和 [源映射](https://www.readings.com.au/assets/main__core.30f2791d.js.map) 后，采用相同的 jQuery 3.7.1、Bootstrap 4.6.2、Swiper 12.2.0、Viewloader 和 Webpack。Viewloader 使用 2.0.2，构建使用 Webpack 5.113.0；原站这两个工具的具体版本未公开确认。SCSS 用 Sass 编译。没有引入 React 或 Vue。

- 主横幅连续滑动：1000 毫秒，自动播放间隔 5 秒，支持拖动、键盘、圆点定位、暂停。
- 书架使用 Swiper：500 毫秒滑动，手机显示 2 本、平板 4 本、桌面 6 本，可拖动或按组翻动。
- 登录、购物车和手机导航使用侧边抽屉，400 毫秒展开和收回；保留原生对话框的焦点、Escape 和背景点击行为。
- 搜索使用 jQuery 展开收回；页头、页脚及目录搜索框统一匹配书名、作者、关键词或完整书号。点击搜索或按回车才查询，输入时不刷新；无需选择搜索字段或匹配模式。目录保留可展开的更多精确筛选。图书菜单支持鼠标悬停与键盘，滚动后页头收紧。
- 图书悬停、分类卡片和滚动入场有过渡效果。系统开启“减少动态效果”时停止自动轮播并关闭装饰动画。

书目已扩展为 763 种，采用统一的 16 类导航。首页“多元书架”从每类选取一本图书，另设文学、历史、科学、计算机和经管书架；桌面菜单、手机导航、首页分类区和目录侧栏使用同一份 `src/categories.json`。所有分类仍调用现有关键词查询接口。

中文插画、缺货预订和业务页面继续保留。无对应封面的书籍显示“封面暂缺”。原站没有可公开核实的后端技术信息，业务服务继续使用已经实现的 Java / Spring Boot / JDBC / MySQL。

## 本地运行

需要 Node.js 24 或以上、已配置好的 Java 后端及本机 MySQL。以下命令从仓库根目录 `BookStore/` 开始，在两个终端分别运行。

终端一：

```powershell
cd bookstore-backend
# 明确使用本机 Java 17，避免系统默认的 Java 8
./start.ps1
```

终端二：

```powershell
cd bookstore-frontend
npm ci
npm run dev
```

打开 <http://127.0.0.1:5173/>。前端默认把 `/api` 转发到 `http://127.0.0.1:8080`，Java 的 8080 端口现在只提供接口。

后端使用其他端口时，复制 `.env.example` 为 `.env`，修改 `BOOKSTORE_API_PROXY` 后重新启动前端。构建命令也会读取 `.env`。配置只放接口地址，数据库账号密码始终保留在后端。

初始测试密码 `Bookstore@2026`，顾客 `demo_customer1`、店员 `demo_admin`、供应商 `demo_supplier1`。已有账号若改过密码，以数据库当前密码为准。

店员工作区新增“书目维护”“库存与入库”“缺书管理”“采购与到货”。这些页面调用后端实际接口，可维护多作者、关键字和套书，登记整批入库，调整库存阈值，从缺书记录生成采购单并分批登记到货。使用前安装 `../bookstore_operations.sql` 和 `../bookstore_business_views.sql`；操作与事务边界见 [库存采购说明](../bookstore-backend/docs/inventory-procurement.md)。

## 构建与部署

```powershell
npm test
npm run build
```

产物是 `dist/`，可放到 Nginx。带内容哈希的 JS / CSS 可以长期缓存，`index.html` 每次检查更新。后端单独运行 JAR；更新页面时不需要重新构建 Java。

`deploy/default.conf.template` 是 Nginx 官方容器模板，启动时替换 `BOOKSTORE_BACKEND_ORIGIN`。它保留完整 `/api/` 路径、请求 Host 和会话 Cookie。建议让浏览器通过同一来源访问页面和 `/api`，前端与 Java 可放在不同服务器。

通过受信任的 Nginx 代理部署时，为 Java 设置 `BOOKSTORE_FORWARD_HEADERS_STRATEGY=framework`，让服务识别原始 HTTPS 来源和主机；Java 接口只向该代理开放。默认 `none` 适合本机直接访问。HTTPS 部署另设 `BOOKSTORE_SECURE_COOKIE=true`。

```powershell
docker build -t bookstore-frontend .
docker run --rm -p 5173:80 -e BOOKSTORE_BACKEND_ORIGIN=http://host.docker.internal:8080 bookstore-frontend
```

这个命令用于 Docker Desktop 访问宿主机 Java；Java 需设置 `BOOKSTORE_BIND_ADDRESS=0.0.0.0`，并使用对应防火墙规则允许容器访问。服务器部署时将变量换成 Java 服务的内网地址。用本机安装的 Nginx 时，将模板中的 `${BOOKSTORE_BACKEND_ORIGIN}` 替换成实际接口来源后再加载配置。

如需浏览器直接访问另一个接口来源：构建前端时设置 `API_BASE_URL=https://api.example.com`，后端设置 `BOOKSTORE_ALLOWED_ORIGINS=https://shop.example.com`，多个来源用逗号分隔，不能使用 `*`。前端所有请求带会话 Cookie，修改请求仍先取 CSRF 令牌。后端白名单默认留空。

真正跨站的 Cookie 还需要 HTTPS、`BOOKSTORE_COOKIE_SAME_SITE=none` 和 `BOOKSTORE_SECURE_COOKIE=true`，且受浏览器第三方 Cookie 策略限制；同源反向代理方式不依赖第三方 Cookie。

## 文件

| 路径 | 用途 |
|---|---|
| `src/index.html` | 中文页面和业务表单 |
| `src/app.js` | 现有接口的页面逻辑 |
| `src/operations.js` | 店员书目、库存、缺书、采购页面逻辑 |
| `src/api.js` | 接口来源、会话、CSRF、超时和中文错误 |
| `src/categories.json` | 与书目清单一致的 16 个分类 |
| `src/motion.js` | Swiper、jQuery、抽屉和页面动效 |
| `src/styles/` | 业务样式与动画样式 |
| `public/assets/readings/` | 已有本地样式、字体、图标、中文插画 |
| `tests/frontend-checks.mjs` | 引用、中文、金额、会话和购物车校验 |
| `deploy/`、`Dockerfile` | 独立部署配置 |

接口对应与功能边界见 [前端说明](../bookstore-backend/docs/readings-frontend.md)。

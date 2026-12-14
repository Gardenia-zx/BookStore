# 书店管理系统 Java 后端

第一版使用 JDK 17、Maven、Spring Boot 和 MySQL 8.0。默认监听 `127.0.0.1:8080`。顾客、店员和供应商可通过页面或 REST 接口接入。

## 中文书店页面

前后端分别启动后打开 `http://127.0.0.1:5173/`；Java 的 8080 端口只提供 API。前端采用 Readings 页面布局，界面名称为“阅享书店”，标题、导航、轮播、登录、购物车和业务提示均已中文化，包含首页书架、搜索筛选、图书详情、登录和购物车抽屉，以及现有接口覆盖的客户、订单、发货、信用、询价和供应商业务。

- 图书使用本地数据库的真实书目、定价和库存；没有封面时明确显示“封面暂缺”。
- 顾客登录后可提交订购、查看订单和发货、维护资料及密码、查看余额与信用、登记询价。
- 店员登录后可管理客户收款与信用、处理订单和分批发货、答复询价、维护供应商并匹配书目。
- 供应商登录后可发布、更新或撤下自己的供书目录。
- 独立前端通过开发代理或 Nginx 访问后端，自动处理会话 Cookie 和 CSRF；下单、入账及发货失败后沿用原业务编号重试。

完整页面与接口对应、资源来源、验证方式和与原站的差异见 [Readings 前端说明](docs/readings-frontend.md)。页面已迁移到 `../bookstore-frontend/`，采用原站的 jQuery、Bootstrap、Swiper、Viewloader 和 Webpack。前端修改后独立构建，不再需要打包 Java；启动与部署见 [独立前端说明](../bookstore-frontend/README.md)。

## 真实图书目录

`../bookstore_real_catalog.sql` 导入 763 种真实出版书目，覆盖 16 个大类和 37 个细分方向，包括科学科普、数理化学、天文地理、生命科学、工程技术、经济管理等。书号使用正式 ISBN，提供书名、作者顺序、出版社、来源版本定价、检索关键词，以及《三体全集》的三册组成。完整资料与逐条来源见 [data/real_book_catalog.json](data/real_book_catalog.json)，来源说明见 [data/README.md](data/README.md)。

已有数据库可以直接执行该 SQL：原来的 10 种占位书目及其订单、发货、缺书和供应商目录引用会迁移到正式 ISBN。原有库存、历史成交单价、订单金额、账户余额及流水保留。重复执行不会重置库存或增加重复期初流水。SQL 需要三个建表脚本全部安装，并至少存在一个店员账号；使用 MySQL 批处理执行时不要添加 `--force`，发生错误应中断连接使事务回滚。

新书的库存和供货报价用于本地业务测试，出版资料来自公开书目；定价对应来源中的具体版本，不是实时零售折扣价。未核实的封面和章节目录留空。修改 JSON 后，可运行 `python scripts/generate_real_catalog.py` 重新生成导入 SQL，再用 `python scripts/check_real_catalog.py` 核对书目与前端分类注册表。本次新增 463 种书目，分类分布与数据保留验证见 [分类扩充报告](data/catalog_balance_report.json)。

首次从空库安装时，在三个建表脚本及增量脚本 `../bookstore_operations.sql`、`../bookstore_business_views.sql`、`../bookstore_performance.sql` 后依次执行 `../bookstore_local_accounts.sql`、`../bookstore_real_catalog.sql`。旧的 `bookstore_demo_data.sql` 已停用，不再插入虚构书籍。本次迁移前的数据库备份保存在 `data/backups/`，该目录已加入 Git 忽略规则。

## 本地测试账号

`../bookstore_local_accounts.sql` 提供 8 个本地测试账号，重复执行保留已有密码、余额与业务记录。为保持已有登录方式，账号名称沿用原值。

下列账号的初始密码统一为 `Bookstore@2026`，用于本地测试。数据库保存的是每个账号独立生成的 Argon2id 哈希。

| 角色 | 登录 ID | 初始余额 | 初始信用 |
|---|---|---|---|
| 店员 | `demo_admin` | — | 可收款、调整信用和发货 |
| 顾客 | `demo_customer1` | 500 元 | 一级，不能透支 |
| 顾客 | `demo_customer2` | 80 元 | 二级，不能透支 |
| 顾客 | `demo_customer3` | 20 元 | 三级，透支额度 200 元 |
| 顾客 | `demo_customer4` | 0 元 | 四级，透支额度 500 元 |
| 顾客 | `demo_customer5` | 0 元 | 五级，不限额透支 |
| 供书商 | `demo_supplier1`、`demo_supplier2` | — | 维护各自的供书目录 |

书号 `9787111641247`（《深入理解Java虚拟机》第3版）初始库存为 0，`9787121411748`（《计算机网络》第8版）为 3 册，`9787229042066`（《三体全集》）是包含三册的套书。`demo_customer2` 的原有订单金额超过余额，可以测试补款后发货。`demo_customer3`、`demo_customer4` 和 `demo_customer5` 可测试透支发货。账户表格为初始值，实际余额随收款和发货变化。

## 代码分层

`src/main/java/lab/bookstore` 按 `controller → service → mapper → MySQL` 调用。

- `controller` 接收 HTTP 请求、校验请求参数并调用业务层。
- `service` 处理业务规则、身份归属、密码验证和事务。发货、入账等事务声明在公开业务方法上。
- `mapper` 集中 SQL，使用 `JdbcTemplate` 和 JDBC 访问数据库。
- `dto` 保存各业务模块的请求参数对象，`config` 保存安全配置和店员初始化配置。
- `exception` 统一转换接口错误，`common` 保存分页校验和记录取值方法。

## 本地启动

1. 空库依次执行上级目录的 `bookstore_lab15.sql`、`bookstore_customer_orders.sql`、`bookstore_procurement.sql`、`bookstore_operations.sql`、`bookstore_business_views.sql`、`bookstore_performance.sql`。已有基础数据库只需备份后依次执行后三个增量脚本，不能重新运行前三个建表脚本。增量迁移与操作说明见 [库存采购说明](docs/inventory-procurement.md)。
2. 首次获取代码时，将 `src/main/resources/application.yml.example` 复制为 `src/main/resources/application.yml`，再设置本机 MySQL 的用户名和密码。本机配置已被 Git 忽略，数据库密码也可通过 `BOOKSTORE_DB_PASSWORD` 环境变量提供。默认连接 `localhost:3306/bookstore`，用户名默认 `root`，密码需要按本机实际情况填写。环境变量可以覆盖这些设置。
3. 在本目录用 JDK 17 或以上编译并运行。已有构建产物时，直接执行 `./start.ps1`。脚本默认使用本机 `$env:USERPROFILE\.jdks\ms-17.0.17`，可用 `./start.ps1 -JavaHome '你的 JDK 目录'` 指定其他 JDK 17 或以上版本。它通过完整路径调用 Java，避免系统 PATH 中的 Java 8 被优先选中。

需要重新构建或首次初始化店员时，按下面方式设置。服务端只对首次缺少的店员账号进行初始化；已有账号时不需要设置这两个店员变量。

```powershell
$env:JAVA_HOME = Join-Path $env:USERPROFILE '.jdks\ms-17.0.17'
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
$env:BOOKSTORE_STAFF_LOGIN = 'store-admin'
$env:BOOKSTORE_STAFF_PASSWORD = Read-Host '首次店员密码（至少 12 字符）' -MaskInput
mvn package
./start.ps1
```

数据库默认连接地址为 `jdbc:mysql://localhost:3306/bookstore?characterEncoding=UTF-8&serverTimezone=Asia/Shanghai`。`BOOKSTORE_DB_URL`、`BOOKSTORE_DB_USER` 和 `BOOKSTORE_DB_PASSWORD` 可以覆盖 YAML 中的本地连接配置。当 MySQL 启用了安全传输要求时，在连接配置中使用适合该实例的 TLS 设置。店员账号建好后，可以移除启动密码环境变量。

前端另开终端运行 `cd ../bookstore-frontend`、`npm ci`、`npm run dev`。默认代理到本机 8080。正式部署将前端 `dist/` 放到 Nginx，转发 `/api` 到独立 Java 服务。

`bookstore.web.allowed-origins` 由 `BOOKSTORE_ALLOWED_ORIGINS` 配置，默认留空用于同源代理；直接跨源访问时填写明确的前端来源。Cookie 的 SameSite 和 Secure 分别由 `BOOKSTORE_COOKIE_SAME_SITE`、`BOOKSTORE_SECURE_COOKIE` 控制，角色与 CSRF 校验继续生效。受信任的 HTTPS 反向代理部署时，另设 `BOOKSTORE_FORWARD_HEADERS_STRATEGY=framework`，并让 Java 只接收该代理的访问。

库存阈值以数据库 `inventory_policy` 为运行时来源。`application.yml` 的 `bookstore.inventory.min-stock-qty`（本地默认 5）或 `BOOKSTORE_MIN_STOCK_QTY` 只在首次启动时初始化，不会覆盖已有阈值。店员在“库存与入库”页面调整后立即重查全部书目。触发器在新建书目、库存或在售状态变化时更新低库存标记；严格低于阈值才登记，0 关闭自动登记。同一书号的活动缺书记录由唯一索引去重，历史记录保留。

## 登录与调用

首次调用 `GET /api/auth/csrf`，保留会话 Cookie 和返回的 `headerName`、`token`。对 POST、PUT 请求，携带同一会话 Cookie，并用返回的名称和值设置 CSRF 请求头。

顾客注册使用 `POST /api/auth/register`，JSON 传 `loginId`、`password`、`name`、`address` 和可选的 `email`。注册后通过 `POST /api/auth/login` 登录，按 `application/x-www-form-urlencoded` 发送 `username` 和 `password`，成功返回 204。登录后重新调用 CSRF 接口取得新令牌。使用 `GET /api/auth/me` 查看当前角色，`POST /api/auth/logout` 退出。

## 业务接口

| 用途 | 路径 |
|---|---|
| 浏览图书和查看图书详情 | `GET /api/books`、`GET /api/books/{bookNo}` |
| 顾客资料与余额流水 | `GET/PUT /api/me/profile`、`GET /api/me/account-entries` |
| 修改自己的密码 | `PUT /api/auth/password` |
| 下单、查询和取消尚未备货的订单 | `GET/POST /api/me/orders`、`GET /api/me/orders/{id}`、`POST /api/me/orders/{id}/cancel` |
| 顾客询价与店员报价 | `GET/POST /api/me/inquiries`、`GET /api/staff/inquiries`、`PUT /api/staff/inquiries/{id}/reply` |
| 店员查看客户、收款和调额度 | `GET /api/staff/customers`、`POST /api/staff/customers/{id}/deposits`、`PUT /api/staff/customers/{id}/credit` |
| 店员查询订单、备货扣款及确认交运 | `GET /api/staff/orders`、`GET /api/staff/orders/{id}`、`POST /api/staff/orders/{id}/shipments`、`POST /api/staff/orders/{id}/shipments/{no}/dispatch` |
| 店员书目维护 | `GET/POST /api/staff/books`、`GET/PUT /api/staff/books/{no}`、`PUT /api/staff/books/{no}/availability` |
| 库存、缺书和采购 | 详见 [新增接口与事务规则](docs/inventory-procurement.md) |
| 店员建立和维护供书商、匹配目录 | `GET/POST /api/staff/suppliers`、`PUT /api/staff/suppliers/{id}`、`GET /api/staff/suppliers/{id}/catalog`、`PUT /api/staff/suppliers/{id}/catalog/{supplierBookNo}/match` |
| 供应商发布、更新或撤下自己的书目 | `GET /api/supplier/catalog`、`PUT /api/supplier/catalog/{supplierBookNo}` |

普通搜索使用 `GET /api/books?q=搜索词`：书名、作者姓名、关键词任一包含输入即返回该书，同书多处命中只返回一行；完整书号也可直接查找。以978或979开头的13位书号去掉空格、连字符后按书号精确查询。`q` 会去除首尾空白，最多255字符，输入中的 `%`、`_`、`!` 按字面匹配。

原有 `bookNo`、`title`、`publisher`、`keyword`、`author`、`authorOrder` 和 `fuzzy` 参数继续用于分类与精确筛选；这些条件与 `q` 取交集。它们默认精确匹配，`fuzzy=true` 使用包含匹配；`q` 的包含匹配不依赖该开关。列表通过 `page`、`size` 分页，页码从0开始。

普通文本搜索以UNION生成去重书号集合，再固定候选集合先于书目视图读取；附加条件过滤后统一分页。少量和无匹配场景减少重复查询，多匹配场景保留候选构建与排序成本。三类输入的真实计划、七次计时与取舍见 [统一搜索优化](docs/search-query-optimization.md)。

### 一笔订单

1. 顾客下单传 `{"requestNo":"order-001","shippingAddress":"收货地址","items":[{"bookNo":"9787040591255","quantity":2}]}`。后端按书号取价并保存折扣，当时库存不足仍可以下单。
2. 店员确认收款后传 `{"receiptNo":"receipt-001","amount":100.00}`。设置三级信用可传 `{"gradeNo":3,"creditLimit":50.00}`。只有三级和四级传具体额度。
3. 店员备货传 `{"requestNo":"shipment-001","items":[{"bookNo":"9787040591255","quantity":1}]}`。扣款、出库、写流水和生成待交运批次在同一个事务内完成。确认交运时传 `{"trackingNo":"TRACK-001"}`。未交运的备货批次仍会计入已备货数量。
4. 同一次下单、入账或备货重试时沿用原请求编号及原业务数据。发生余额不足、超出库存、重试内容冲突等情况，API 返回 409。

## 验收

`scripts/smoke.ps1` 使用独立 MySQL 数据目录和临时 Java 进程验证登录、角色、订单、发货和并发事务。需要在允许本机回环 TCP 的环境中运行，脚本结束会清理临时数据。

```powershell
mvn package
Push-Location ../bookstore-frontend
npm test
npm run build
Pop-Location
pwsh -File scripts/smoke.ps1 -Java "$env:JAVA_HOME/bin/java.exe"
```

当前交付包含书目维护、库存入库与流水、缺书管理、采购与分批到货、客户、订单、发货、供书商目录和查询的 REST 服务及独立中文前端。界面继续采用已确认的 B/S 方案，自动信用升级和邮件通知尚未实现。

## 业务视图

书目、采购明细、缺书概览和订单汇总查询已接入四个 INVOKER 视图，保留原事务锁和写入规则。原业务44项、视图23项、订单分页/索引4项和统一搜索13项，完整隔离验收共84项断言。安装、计算口径、可更新性与权限验证见 [业务视图说明](docs/business-views.md)。

订单列表采用先过滤分页、再连接按单汇总视图，时间索引支持全局最近订单取数。实测和大OFFSET限制见 [订单查询优化](docs/order-query-optimization.md)。

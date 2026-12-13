# BookStore · 阅享书店

基于 Java、MySQL 和独立中文前端的书店管理课程项目，覆盖书目、库存、采购、客户信用、订单与分批发货。提供顾客、店员和供书商三种角色，前后端可以分别构建和部署。

书目数据包含 **763 种真实出版图书、16 个大类、37 个细分方向**，保留 ISBN、作者顺序、出版社、来源版本定价和检索标签。套书以一个书号管理，按整套出入库。

## 功能

| 模块 | 支持内容 |
|---|---|
| 网上书店 | 中文首页、动态轮播、分类书架、图书详情、购物车；按书号、书名、作者、出版社和关键字查询 |
| 书目维护 | 新建、编辑、启用和停用；一至四位有序作者、最多十个关键字、目录、封面和套书分册 |
| 库存管理 | 多书整批入库、入库凭证和库存流水；数据库触发器自动标记低库存 |
| 缺书与采购 | 人工登记、需求调整、历史状态、采购单生成、分批到货、关闭剩余采购、防重复采购和超量入库 |
| 客户与信用 | 注册、个人资料、密码修改、余额流水、店员收款、五级信用及折扣和透支规则 |
| 订单与发货 | 多书订购、缺货预订、历史价格快照、分批备货扣款、库存扣减、交运及订单状态 |
| 供书商 | 供书商账号与资料、独立供货目录、书目匹配 |
| 询价与报价 | 顾客登记未收录书目的询价，店员答复与报价 |

库存、流水、到货记录和缺书状态在同一事务中提交；发货扣款与扣库存共同提交。业务编号用于重复请求核对，条件更新、行锁和数据库唯一约束防止重复入库、重复扣款和并发超卖。

## 技术与目录

- 后端：Java 17、Spring Boot 3.4.3、Spring Security、JDBC / JdbcTemplate、MySQL 8；按 `controller → service → mapper` 分层。
- 前端：jQuery 3.7.1、Bootstrap 4.6.2、Swiper 12.2.0、Viewloader、Webpack 和 SCSS。
- 认证：Cookie 会话、角色授权、CSRF 校验，密码使用 Argon2id 哈希。

```text
BookStore/
├── bookstore-backend/          # Java 后端、业务说明、数据清单和验收脚本
│   ├── src/main/java/          # controller / service / mapper / dto / config
│   ├── src/main/resources/    # application.yml.example
│   ├── data/                   # 真实书目与来源、分类导入报告
│   └── scripts/                # SQL 生成、迁移备份与隔离验收
├── bookstore-frontend/         # 中文页面、交互、样式和独立部署配置
│   ├── src/
│   ├── public/
│   ├── tests/
│   └── deploy/
├── bookstore_lab15.sql         # 书目、作者、出版社、供应商、套书及库存流水
├── bookstore_customer_orders.sql # 账号、信用、客户、订单、发货与询价
├── bookstore_procurement.sql   # 缺书与采购基础表
├── bookstore_operations.sql    # 增量字段、入库凭证、阈值及触发器
├── bookstore_business_views.sql # 四个业务查询视图
├── bookstore_performance.sql   # 订单查询的时间索引增量脚本
├── bookstore_local_accounts.sql # 本地测试账号与初始业务数据
└── bookstore_real_catalog.sql  # 真实图书目录及初始库存
```

## 本地运行

需要 **JDK 17、Maven 3.9+、MySQL 8.0.16+、Node.js 24+**。以下命令使用 PowerShell；`java`、`mvn`、`mysql`、`node` 和 `npm` 需可从终端访问。

### 1. 获取代码与配置

```powershell
git clone https://github.com/Gardenia-zx/BookStore.git
cd BookStore
Copy-Item bookstore-backend/src/main/resources/application.yml.example bookstore-backend/src/main/resources/application.yml
```

本机 `application.yml` 已被 Git 忽略。设置其中的 MySQL 连接信息，或在启动后端的终端中设置环境变量。示例使用 PowerShell 7 的隐藏密码输入：

```powershell
$env:BOOKSTORE_DB_USER = 'root'
$env:BOOKSTORE_DB_PASSWORD = Read-Host '本机 MySQL 密码' -MaskInput
```

默认数据库为 `localhost:3306/bookstore`，后端监听 `127.0.0.1:8080`。可以用 `BOOKSTORE_DB_URL` 覆盖数据库地址。

### 2. 初始化空数据库

在仓库根目录启动 MySQL 客户端：

```powershell
mysql --default-character-set=utf8mb4 -u root -p
```

在 MySQL 提示符下**依次**执行：

```sql
source bookstore_lab15.sql;
source bookstore_customer_orders.sql;
source bookstore_procurement.sql;
source bookstore_operations.sql;
source bookstore_business_views.sql;
source bookstore_performance.sql;
source bookstore_local_accounts.sql;
source bookstore_real_catalog.sql;
exit;
```

前三个建表脚本用于空库，不能在已经建好的数据库中重复执行。已有本项目基础表时，先备份，再依次执行 `bookstore_operations.sql`、`bookstore_business_views.sql`、`bookstore_performance.sql` 做增量升级；具体步骤见 [库存与采购说明](bookstore-backend/docs/inventory-procurement.md) 和 [订单查询优化](bookstore-backend/docs/order-query-optimization.md)。本地账号与真实书目导入脚本可重复执行，不重置既有余额、库存和历史订单。

### 3. 启动后端

在设置好数据库环境变量的终端中运行：

```powershell
cd bookstore-backend
java -version
mvn package
java -jar target/bookstore-backend-0.1.0.jar
```

`java -version` 应显示 Java 17。系统默认 Java 为 8 时，应先让 `JAVA_HOME` 指向 JDK 17，再将其 `bin` 放到 `PATH` 前面。后端单独提供 `/api`，首页由前端服务提供。

### 4. 启动前端

另开终端，在仓库根目录运行：

```powershell
cd bookstore-frontend
npm ci
npm run dev
```

浏览器打开 **[http://127.0.0.1:5173/](http://127.0.0.1:5173/)**。开发服务器将 `/api` 代理到本机 8080；需要更改接口地址时，复制前端 `.env.example` 为 `.env` 并修改 `BOOKSTORE_API_PROXY`。

## 本地测试账号

以下账号来自 `bookstore_local_accounts.sql`，仅用于本地功能演示与验收。初始密码统一为 **`Bookstore@2026`**；已有账号若修改过密码，以实际密码为准。部署到其他环境时自行设置账号与密码。

| 角色 | 登录账号 | 可测试内容 |
|---|---|---|
| 店员 | `demo_admin` | 书目、入库、阈值、缺书、采购、收款、信用与发货 |
| 顾客 | `demo_customer1`、`demo_customer2` | 普通余额支付与不能透支的规则 |
| 顾客 | `demo_customer3`、`demo_customer4` | 有额度限制的透支发货 |
| 顾客 | `demo_customer5` | 五级信用、不限额透支规则 |
| 供书商 | `demo_supplier1`、`demo_supplier2` | 发布与维护各自供货目录 |

库存阈值以数据库 `inventory_policy` 为运行时来源。配置文件的默认值 **5** 只用于首次初始化；以后在店员“库存与入库”页面调整，保存时重新检查全部书籍。阈值为 0 时关闭自动缺书登记，人工需求保留。

## 构建、验证和部署

```powershell
# 在仓库根目录执行
mvn -f bookstore-backend/pom.xml package
npm --prefix bookstore-frontend test
npm --prefix bookstore-frontend run build
```

后端产物为 `bookstore-backend/target/bookstore-backend-0.1.0.jar`；前端产物为 `bookstore-frontend/dist/`，可部署到 Nginx，与 Java 服务分开运行。代理、跨源会话和 Docker 配置见 [前端部署说明](bookstore-frontend/README.md)。

完整业务验收需要 Windows、PowerShell 7.4+、MySQL 8 服务端及命令行工具。先完成前后端构建，再指定 Java 17 可执行文件：

```powershell
pwsh -File bookstore-backend/scripts/smoke.ps1 -Java "$env:JAVA_HOME/bin/java.exe"
```

脚本创建独立临时 MySQL 数据目录和 Java 进程，执行 **84 项断言（原业务 44 项、视图 23 项、订单分页与索引 4 项、统一搜索 13 项）**，包括角色授权、重复请求、库存与余额并发、分批到货、超量拒绝、价格快照、整批回滚、订单分页，以及跨字段搜索、去重、字面匹配与书号识别，结束后清理临时数据。MySQL 安装位置不同时，可用 `-MysqlBin` 指定其 `bin` 目录。修改书目清单后还可用 Python 运行 `bookstore-backend/scripts/check_real_catalog.py`，检查 ISBN、分类与 SQL 可复现性；迁移备份工具另需 PyYAML。

## 进一步说明

- [后端配置、业务接口与账号说明](bookstore-backend/README.md)
- [书目、库存、缺书和采购事务设计](bookstore-backend/docs/inventory-procurement.md)
- [四个业务视图及验证说明](bookstore-backend/docs/business-views.md)
- [订单查询优化、实测及深分页限制](bookstore-backend/docs/order-query-optimization.md)
- [前端启动与独立部署](bookstore-frontend/README.md)
- [页面与接口对应](bookstore-backend/docs/readings-frontend.md)
- [真实图书数据来源](bookstore-backend/data/README.md)
- [第三方资源说明](THIRD_PARTY_NOTICES.md)

界面采用已确认的 B/S 方案。自动信用升级、顾客缺书请求与邮件通知尚未实现。模糊查询沿用数据库包含匹配，没有额外搜索引擎或倒排索引。

本仓库只收录书店相关源码、静态资源、建表与初始化数据。本机数据库密码、数据库备份、运行日志、编译产物、依赖目录、IDE 配置和工作区内其他课程资料由 `.gitignore` 排除。

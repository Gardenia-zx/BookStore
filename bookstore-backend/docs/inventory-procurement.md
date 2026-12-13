# 书目、库存、缺书与采购

店员登录前端后，从业务导航或页脚进入“书目维护”“库存与入库”“缺书管理”“采购与到货”。账号和原有顾客、订单功能继续沿用。

## 已有数据库升级

先停止旧后端，再备份并依次执行根目录的 `bookstore_operations.sql`、`bookstore_business_views.sql` 和 `bookstore_performance.sql`。四个业务视图与权限验证见 [视图说明](business-views.md)。该脚本增加表、列、存储过程和两个触发器，不重建已有表，不重置书籍、库存、订单、余额或流水。脚本可以重复执行；MySQL DDL 会隐式提交，升级失败应修正后重跑，不能依赖事务回滚 DDL。

本地也可运行以下命令。脚本读取现有 `application.yml` 及环境变量，通过子进程环境传递数据库密码，不把密码写入命令行。备份和核验报告写入已忽略的 `data/backups/`。

```powershell
cd BookStore
python bookstore-backend/scripts/migrate_operations.py --apply
python bookstore-backend/scripts/migrate_operations.py --script views --apply
```

需要 MySQL 8 命令行工具、Python 和 PyYAML。后端数据库账号需要已有表的 SELECT/INSERT/UPDATE/DELETE 和存储过程 EXECUTE 权限；建表与创建触发器使用有权限的迁移账号。不要在迁移过程中使用 `--force` 忽略 SQL 错误。

完成后使用 Java 17 重新构建并启动后端，前端独立构建或使用现有开发服务器。应用首次启动以 YAML 的 `bookstore.inventory.min-stock-qty` 初始化数据库阈值，以后保留数据库值；每次启动会重新核对活动缺书状态。若缺少迁移脚本，启动会失败，请先安装脚本。

## 页面操作

1. **书目维护**：查询、新建、编辑、停用或启用书目；维护一至四位有序作者、最多十个关键字、目录、封面和套书分册。套书至少两册，库存按整套计算。已有库存、订单、采购或出入库记录后禁止改变单册/整套计量方式；书号不可更改。作者同名时选具体编号，不会修改其他书籍的作者姓名。停用会保留业务历史，并阻止新的订购；已有订单仍可发货。
2. **库存与入库**：普通入库可填写多行书号和数量，整批提交；采购到货应从采购单进入。可以查看入库凭证、按书号查询最近一百条库存流水、调整最低库存。库存不能在书目编辑中直接改写。
3. **缺书管理**：查看活动和历史记录、登记人工需求、修改待处理的人工剩余数量、取消人工需求。新登记是追加需求，修改是替换剩余总量。正在采购的记录需先关闭未完成采购单再修改。取消人工需求时，仍低于阈值的自动需求继续保留。
4. **采购与到货**：从缺书列表选择一个或多个品种，指定同一家供书商，创建采购单；按每批实际到货数量入库，允许部分到货。未到货填 0。关闭采购单后保留已到货部分，不再接受剩余到货，尚未满足的缺书需求恢复待处理。

## 缺书数量与状态

最低库存为全店统一阈值，运行时存储在 `inventory_policy`。严格满足 `stock_qty < min_stock_qty` 才触发低库存，等于阈值不触发；阈值 0 关闭自动登记。修改阈值会在同一事务中锁住书目并重新核对全部书籍。

同一本书只允许一条 `PENDING` 或 `PURCHASING` 缺书记录，数据库生成列和唯一索引负责最后一道去重。自动登记与人工登记合并在该活动记录中；原始人工请求另外保存在 `shortage_registration`，用于重试核对与追溯。结束后保留记录和关闭时间，不做物理删除。

```text
库存缺口 = 在售且阈值 > 0 ? max(阈值 - 当前库存, 0) : 0
待补需求 = max(人工剩余数量, 库存缺口)
可新增采购数量 = max(待补需求 - 未关闭采购单待到货总量, 0)
```

人工需求按“需要补入的数量”解释；入库会一次性冲减人工剩余数量。这不是为某位顾客保留的库存。未找到书目走现有询价流程，顾客预订、顾客缺书请求关联与邮件提醒未在本轮新增。

有未到货采购量则为 `PURCHASING`；没有未到货采购量，但仍有人工需求或库存不足则为 `PENDING`；两者均满足后为 `RESOLVED`。仅在无自动需求、无待到货采购时取消人工需求，状态才变为 `CANCELLED`。采购全部到货后如果期间又发生销售，采购单可以是 `RECEIVED`，缺书记录仍是 `PENDING`。

两个数据库触发器覆盖新增书目和库存/在售状态变化，只创建或更新低库存标记。Java 在业务事务末尾统一核算状态，避免某一行刚入库时提前解决整个采购需求。直接执行 SQL 改库存不能代替正常入库业务：它不会生成凭证与流水，也不会完成采购状态核算；如有维护性 SQL，随后应通过阈值重查或重启进行状态核对。

## 原子性、并发和重试

- 入库凭证、库存增量、库存流水、采购到货关联、人工剩余量和最终状态在同一个 InnoDB 事务中提交。后续任何一步失败，整批回滚。
- 普通入库与采购接收使用 `requestNo` 标识一次实际到货批次。相同编号和内容重试返回原凭证；同一编号不同内容返回 409。采购单号不能充当所有到货批次共用的请求号。
- 人工登记和创建采购单也有唯一请求编号；原始请求内容用于核对，已处理之后仍可重试原请求。页面提交失败时保留本次请求号，成功后才换号。
- 涉及同一本书的修改先锁书籍，再处理缺书和采购记录；多书按固定书号顺序加锁。接收和关闭采购单锁住该单的全部书籍，重新读取到货合计，防止超量接收。
- 数量必须为正整数，单行上限一百万，普通入库及采购单每次最多一百行。库存增加有 INT 上限检查；采购数量不能超过尚未覆盖的需求，到货数量不能超过订单剩余量。
- 发货仍采用客户、订单与书籍锁和条件库存扣减，扣款与扣库存共同提交。数据库死锁或锁等待失败返回 409，保留原请求编号稍后重试；不在事务失败后继续写入。
- 价格调整只改变当前书目定价，历史订单继续使用原成交单价与折扣快照。书目与采购详情采用一致的只读快照，避免读到跨事务混合的表头与明细。停用不会删除历史订单、采购或流水。

## 新增接口（均需 STAFF）

| 方法 | 路径 | 用途 |
|---|---|---|
| GET / POST | `/api/staff/books` | 查询（`q/page/size`）、新建书目 |
| GET | `/api/staff/books/metadata` | 作者、出版社、供书商候选 |
| GET / PUT | `/api/staff/books/{no}` | 查看含停用书目、编辑 |
| PUT | `/api/staff/books/{no}/availability` | `{"active":true}` 启用或停用 |
| GET / PUT | `/api/staff/inventory/policy` | 读取 / 设置 `{"minStockQty":5}` |
| GET / POST | `/api/staff/inventory/receipts` | 入库列表 / 普通入库 |
| GET | `/api/staff/inventory/receipts/{id}` | 入库凭证与明细 |
| GET | `/api/staff/inventory/movements` | 库存流水（`bookNo/page/size`） |
| GET / POST | `/api/staff/shortages` | 列表（`status/page/size`） / 人工登记 |
| PUT | `/api/staff/shortages/{id}` | 修改 `remainingQty` 和可选 `supplierId` |
| POST | `/api/staff/shortages/{id}/cancel` | 取消人工需求 |
| GET / POST | `/api/staff/purchases` | 列表 / 创建采购单 |
| GET | `/api/staff/purchases/{id}` | 采购明细及累计到货 |
| POST | `/api/staff/purchases/{id}/receipts` | 本批到货入库 |
| POST | `/api/staff/purchases/{id}/close` | 关闭剩余采购 |

普通入库和采购到货：`{"requestNo":"arrival-001","items":[{"bookNo":"9787111641247","quantity":3}]}`。人工登记：`{"requestNo":"lack-001","bookNo":"9787111641247","quantity":10,"supplierId":1}`。采购单：`{"requestNo":"po-001","supplierId":1,"items":[{"shortageId":1,"quantity":10}]}`。列表页码从 0 开始，每页最多一百条；缺书列表默认仅活动记录，`status=ALL` 包含历史。

## 验证

`scripts/smoke.ps1` 启动独立临时 MySQL 和 Java 后端，完成原有订单发货测试后运行 `scripts/operations-checks.ps1`。覆盖书目多表回滚、在售状态、库存计量保护、触发器去重、阈值重查、重复登记、采购幂等、分批到货、超量拒绝、并发重复采购、并发到货、关闭采购、整批入库回滚，以及增量迁移重复执行。真实数据库不用于这些破坏性测试。

```powershell
$env:JAVA_HOME = Join-Path $env:USERPROFILE '.jdks\ms-17.0.17'
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
mvn -f bookstore-backend/pom.xml package
npm --prefix bookstore-frontend test
npm --prefix bookstore-frontend run build
pwsh -File bookstore-backend/scripts/smoke.ps1 -Java "$env:JAVA_HOME/bin/java.exe"
```

若原有 JAR 正在运行，可先用 `mvn -f bookstore-backend/pom.xml -Poperations-qa package` 生成 `target-operations/` 中的独立测试产物，再传 `-Jar bookstore-backend/target-operations/bookstore-backend-0.1.0.jar` 给测试脚本。正常发布前仍需停止旧进程并构建默认产物。

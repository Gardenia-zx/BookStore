# 四个业务视图

界面继续采用已确认的 B/S 方案。视图封装查询口径；写入、条件库存更新、业务编号核对和基础表加锁仍由现有 Service 事务负责。四个视图已被 Mapper 实际调用，并非只在数据库建立空闲对象。

## 安装与升级

空库先执行 `bookstore_lab15.sql`、`bookstore_customer_orders.sql`、`bookstore_procurement.sql`、`bookstore_operations.sql`，再执行根目录的 `bookstore_business_views.sql`、`bookstore_performance.sql`，最后导入本地账号和真实书目。已有四个基础/增量脚本的数据库，只需备份后安装视图脚本，不重建表。

本地可使用现有迁移工具（需要 Python、PyYAML 和 MySQL 8 命令行）：

```powershell
python bookstore-backend/scripts/migrate_operations.py --script views --apply
python bookstore-backend/scripts/migrate_operations.py --script performance --apply
```

该命令先进行含存储程序、触发器和事件的逻辑备份，再执行视图迁移；对除 `schema_migration` 外的全部基础表做 JSON 行快照与哈希核验，包括书目启停、库存、阈值、缺书、采购、余额和流水。报告与备份保存在已被 Git 忽略的 `bookstore-backend/data/backups/`。`schema_migration` 会新增视图版本标识，这是预期变化。

脚本可重复执行，使用 `CREATE OR REPLACE` 保留业务表数据。MySQL DDL 隐式提交，失败时修正后重跑，不依赖事务整体回滚视图定义。启动后端前必须安装视图，缺少迁移标识时应用会给出脚本名称。

## 视图粒度与字段

| 名称 | 一行的含义 | 主要字段 | 调用位置 |
|---|---|---|---|
| `v_book_catalog` | 一本在售图书 | `book_no`、题名、类型、出版社、现价、库存、目录、封面 | `BookMapper.browse/detailHeader` |
| `v_purchase_item_progress` | `(purchase_order_id, shortage_id)` 对应的一条采购明细 | 书号、订购量、累计到货量、未收到量、有效在途量 | `ProcurementMapper.items`、`StockMapper.openQuantity` |
| `v_shortage_overview` | 一条缺书记录，包含活动和历史 | 库存、阈值、人工剩余量、库存缺口、待补量、在途量、可采购量 | `StockMapper.shortages/shortageDemand` |
| `v_order_summary` | 一张顾客订单 | 单头字段、历史成交金额、订购量、已备货量、已交运量 | `OrderMapper.list/detailHeader` |

### 在售书目

通过 `book JOIN publisher` 展示出版社名称，只保留 `is_active=TRUE` 的书目。作者和关键词继续用 `EXISTS` 筛选，详情仍独立读取有序作者、关键词和分册，因此多作者、多关键词不会展开成多条书目。店员维护仍查询基础表，可查看停用书目。

### 采购进度

`received_qty` 取该采购明细关联库存入库流水的累计数量；没有到货时为 0。订单、书籍和缺书信息是一对一连接，到货明细是唯一需要汇总的一对多关系。

```text
remaining_qty = ordered_qty - received_qty
open_qty = 采购单为 OPEN/PARTIAL 时取 remaining_qty，否则为 0
```

例：采购 10、收到 6 后关闭，仍保留 `remaining_qty=4`，但 `open_qty=0`。关闭的未收量不继续抵扣新的需求。视图保留实际差额，应用事务仍检查每批到货不超收。

### 缺书概览

```text
stock_gap_qty = 在售且阈值 > 0 ? max(阈值 - 库存, 0) : 0
needed_qty = 活动记录 ? max(人工剩余量, stock_gap_qty) : 0
open_qty = 同一 shortage_id 的采购进度视图中有效在途量之和
available_qty = 活动记录 ? max(needed_qty - open_qty, 0) : 0
```

已解决或取消的历史记录不会因当前库存降低而重新显示可采购量。配置尚未初始化时按阈值 0 计算，保留缺书行。接口仍按状态和分页过滤；列表直接读取汇总字段，去除了原先逐行再查询在途量的过程。

创建采购单仍先按书号顺序锁住基础表书籍，再锁缺书行，随后读取视图中的 `available_qty` 校验；视图不是锁，也不替代事务。阈值重查、采购关闭、普通入库、分批到货和发货的原有事务边界继续生效。

### 订单汇总

按当前订单分别汇总订购明细和发货明细，再与订单主表连接，避免两种明细相互展开造成重复金额。订单视图使用两个 LATERAL 相关汇总；OrderMapper 先在主表按顾客和状态过滤、按时间及编号分页，再连接该视图。列表与详情继续共用这一汇总口径。执行计划与结果对照见 [订单查询优化](order-query-optimization.md)。

- `amount = SUM(ordered_qty * sale_unit_price)`，使用订单成交价，不使用当前书价。
- `ordered_qty` 为订购量合计。
- `prepared_qty` 为所有 READY 和 DISPATCHED 批次的出库数量，READY 已实际扣款扣库存。
- `dispatched_qty` 只统计 DISPATCHED 批次。
- 空订单返回 0 金额和 0 数量；应用正常下单仍要求非空明细。

订单接口保留原字段，并增加 `ordered_qty`、`prepared_qty`、`dispatched_qty`。顾客查询仍由后端根据登录账号追加 `customer_id` 条件；共用一个数据库账号的应用不能靠视图自动识别不同网站顾客。订单详情的单头、明细和发货记录在同一只读快照中读取。

## 可更新性与权限

四个视图均明确使用 `SQL SECURITY INVOKER`，按调用数据库账号的权限执行，未写入固定的高权限 DEFINER。调用者除视图权限外还需要所引用底表/视图的相应权限，单独授予视图 SELECT 不会提升其底表权限。

隔离 MySQL 8.0.44 的实际元数据为：

| 视图 | `IS_UPDATABLE` | 业务使用方式 |
|---|---|---|
| `v_book_catalog` | YES | 应用只读；事务内更新题名后回滚已验证；`CHECK OPTION` 拒绝通过该视图将书目变为停用 |
| `v_purchase_item_progress` | NO | 聚合查询 |
| `v_shortage_overview` | NO | 派生汇总查询 |
| `v_order_summary` | NO | 派生汇总查询 |

所有正式业务写入继续使用基础表和原 Service。视图本身不会自动生成库存流水，不用于直接修改库存、余额或采购状态。授权可将专门报表账号限制为 SELECT；应用业务账号、迁移账号与真实库最小权限的全面调整仍是独立工作项。

## 验证与限制

`scripts/views-checks.ps1` 由 `scripts/smoke.ps1` 在隔离数据库执行，包含视图23项及订单分页/索引回归4项；连同原44项和 `scripts/search-checks.ps1` 的统一搜索13项，共84项。视图部分覆盖：

- 四个视图存在、INVOKER、真实可更新性和 CHECK OPTION。
- 多作者、多关键词不重复书目，停用书目与店员维护分开。
- 多书、多批发货金额不倍增，现价变化不改历史订单；顾客归属限制保留。
- 多采购单、多批到货按明细汇总；关闭采购后恢复需求；历史缺书量为 0。
- 配置缺行、空订单等边界。
- 只读账号的查询授权、拒绝写入、拒绝读账号哈希及店员视图。
- 视图迁移重复执行保持库存、余额和流水。

视图是查询定义，不是永久缓存，不保证查询提速。订单实验已保存三阶段执行计划和七次原始测量，验证缩小汇总范围与时间索引的收益；大OFFSET仍有扫描及排序成本。统一搜索优化与专项恢复验收分别记录。

普通文本搜索现将书号、书名、作者、关键词的命中书号通过UNION去重，候选集合STRAIGHT_JOIN本视图；在售、出版社及附加筛选仍受原口径约束，最后统一分页。未将包含匹配误记成范围定位，三类输入有不同收益与代价，见 [统一搜索优化](search-query-optimization.md)。

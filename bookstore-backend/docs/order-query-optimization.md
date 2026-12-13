# 订单列表查询优化

2026-12-13，经用户逐步分析、手动计划测试并授权，接入订单列表优化。只涉及订单读取，不改变库存、扣款和发货事务；书籍、作者、关键词和包含检索的进一步优化留待讨论。

## 实现

- OrderMapper.list在customer_order中先按顾客和状态过滤，再按ordered_at DESC、order_id DESC分页。
- v_order_summary保留INVOKER、历史成交价、备货及交运口径，两个LATERAL汇总按当前order_id读取明细，列表和详情共用。
- bookstore_performance.sql可重复安装idx_order_time(ordered_at)。InnoDB索引包含主键order_id，可支持本次双字段同向倒序取数。
- 主库未导入合成数据。先分别备份、更新视图与索引，再核对28张业务表逐行JSON哈希和实际接口。

## 用户手动计划

两万单原查询142ms，改写5.59ms，加时间索引0.511ms，均为用户在会话提供的单次EXPLAIN ANALYZE顶层耗时。它们不是下面重复测量的中位数，不混合统计。

## 实际后端SQL重复测量

隔离实例两万单、59988条订购明细、24993条发货明细；每条预热2次、正式7次；单并发、同一PyMySQL TCP连接，计execute+fetchall，排除建连和EXPLAIN。阶段依次执行，热缓存，不代表冷启动或并发吞吐。

| 方案 | 七次原始毫秒 | 中位数 ms |
|---|---|---:|
| before | 78.7210, 74.6772, 73.2718, 76.7064, 75.6124, 77.7123, 74.3629 | 75.6124 |
| sql_only | 7.1386, 6.4086, 6.1496, 5.8529, 6.2148, 5.7401, 6.3164 | 6.2148 |
| sql_and_index | 1.0888, 0.8160, 0.7644, 0.9229, 0.8534, 0.9034, 0.8557 | 0.8557 |

40组顾客/状态/页码结果逐行一致，71项隔离业务断言通过。完整原始SQL、计划、CSV与结果哈希在被忽略的data/backups/order-query-20261213-160348/，报告附件有副本。索引在测试库占28个16KiB页，约448KiB；增加写入维护成本，本轮不宣称写吞吐无影响。

## 深分页限制

大OFFSET仍需跳过记录，非覆盖索引可能回表；优化器可以改选全表扫描与filesort。本次保留现有随机跳页方式，不使用FORCE INDEX、延迟关联或游标分页。首页收益不保证所有页都读取20条。空结果和深分页实测见原始记录。

## 复跑与安装

```powershell
python bookstore-backend/scripts/order_query_benchmark.py --admin-config <本机隔离实例的私有连接JSON>
python bookstore-backend/scripts/migrate_operations.py --script views --apply
python bookstore-backend/scripts/migrate_operations.py --script performance --apply
```

性能脚本拒绝3306及非隔离目录目标，执行后恢复测试库原视图和索引可见性；连接JSON不提交。安装命令用于已备份的本机库，代码构建后运行新版JAR。DDL隐式提交，失败后不能靠ROLLBACK撤销；回退可恢复备份中的旧视图、删除本轮索引并清理两条对应迁移标记，不覆盖业务行。

本轮尚未提交或推送。原始口令、数据库备份与个人报告均由Git忽略。

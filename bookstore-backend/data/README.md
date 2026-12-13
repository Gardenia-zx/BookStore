# 图书数据来源

`real_book_catalog.json` 保存 763 种书目的 ISBN、版本题名、责任者、出版社、定价、来源链接和来源页码。ISBN 均通过 ISBN-13 校验。编者、机构责任者及作者署名按来源记录，并保留新增书目的原始署名；不自行补全缺失署名。新华书店详情存在独立作者、译者字段时，只取作者字段。

最初导入的 290 种书目取自河南省政府采购网公开的 [2024 年图书采购附件](https://xinmi.zfcg.henan.gov.cn/cmsweb81e27e/nas/webfile2024/henan/rootfiles/2024/07/26/08154c950d1e4b9480f25461ae6a1166.pdf)。`source_page` 为从 1 开始的 PDF 物理页码。过滤了多行解析破损、作者不完整、缺少组成信息的套装和部分简化题名易混淆的版本。图书价格沿用该附件中具体 ISBN 对应的定价。

最初另有 10 种计算机图书及套书分别保存出版社、图书馆馆藏或其他公开书目链接。例如《数据库系统概论》第6版采用[高等教育出版社书目](https://www.hep.com.cn/book/show/2b3ace22-0c3f-4067-b319-3196c29d0744)，《软件工程导论》第6版采用[清华大学出版社书目](https://www.tup.tsinghua.edu.cn/bookscenter/book_05016406.html)，《设计模式》采用[图书馆馆藏书目](https://jp.tfswufe.edu.cn/opac/book/7d2037b74a740973a852c5f1fe6e0976)。`unlisted_supplier_books` 另记录供应商询价流程使用、尚未收录本店的一种真实书籍。

2026-12-11 新增 463 种真实书目：459 种取自[科学出版社官网](https://www.ecsponline.com/)，4 种取自[新华书店网上商城](https://item.xhsd.com/)。出版社记录保存 `source_url`、`source_listing_url` 和原始署名 `source_author`，新华书店记录采用商品页的原定价，并区分作者与译者。ISBN、署名或原定价不完整、明显为套装但缺少完整分册信息的候选不采用。历史版本定价用于本地业务测试，并非实时折扣价。

书目清单的 `categories` 定义 16 个大类；每本书记录 `category`、`subcategory`，共 37 个不同的细分标签。既有书目的检索标签保留，并追加统一分类和细分标签，仍满足每书最多 10 个关键词。数据库沿用 `book_keyword`，前端通过原有 `/api/books?keyword=分类名&fuzzy=false` 精确筛选，无需修改 Java 接口。共享的前端分类注册表位于 `bookstore-frontend/src/categories.json`。

当前分类分布：

| 分类 | 种数 |
|---|---:|
| 文学小说 | 95 |
| 历史文化 | 112 |
| 科学科普 | 40 |
| 数理化学 | 40 |
| 天文地理 | 40 |
| 生命科学 | 40 |
| 计算机技术 | 40 |
| 工程技术 | 40 |
| 经济管理 | 40 |
| 哲学心理 | 40 |
| 社会法律 | 40 |
| 语言学习 | 56 |
| 艺术设计 | 40 |
| 教育成长 | 40 |
| 生活健康 | 40 |
| 少儿读物 | 20 |

库存、供应商报价、供货量和检索标签属于本地应用数据，不是现实书店或供应商的实际库存与报价。没有经过核对的封面和章节目录留空。旧占位书目的历史订单及库存流水仅替换所引用的书号，历史数量、时间、成交价格和业务事件编号不重写。

运行 `python scripts/generate_real_catalog.py` 可以从 JSON 生成上级工作区的 `bookstore_real_catalog.sql`。执行 SQL 前先备份数据库；在 MySQL 批处理中不加 `--force`，保证任何失败立即结束并回滚尚未提交的事务。SQL 保持外键检查开启，通过先插入新书和订单明细、迁移引用、最后移除旧书的顺序处理迁移。

`backups/` 是本机迁移前的数据库备份，含本地账户和业务数据，已通过 `.gitignore` 排除。

本次分类扩充的实际导入及 API 检查记录在 `catalog_balance_report.json`，包括导入前后数量、16 类实际分布、原有业务记录保留和重复导入结果。原 300 种书目的首次迁移报告保留在 `real_catalog_import_report.json`。

运行 `python scripts/check_real_catalog.py` 检查 ISBN、作者数量、定价精度、分类覆盖、关键词数量、前端注册表一致性和 SQL 可复现性。导入时若既有关键词槽位与清单冲突，SQL 会回滚，不覆盖自定义关键词。

本次导入前的备份为 `backups/bookstore-before-category-balance-20261211.sql`；套装格式复核前另有 `backups/bookstore-before-format-review-20261211.sql`。原有订单、余额、书价、库存及历史流水均已比对保留，全部书目库存与流水核对无差异。

# 阅享书店前端与接口对应

页面已迁移到 `../../bookstore-frontend/`，与 Spring Boot 分开构建和部署。采用原站的 jQuery 3.7.1、Bootstrap 4.6.2、Swiper 12.2.0、Viewloader 和 Webpack，并保留原有 Cookie 会话与 CSRF 校验。开发服务器和 Nginx 均可代理 `/api` 到 Java；也支持明确白名单的直接跨源访问。详见 [独立前端运行与部署](../../bookstore-frontend/README.md)。视觉参考为 [Readings](https://www.readings.com.au/)，原站版式由 [TRiC](https://tric.studio/projects/readings/) 设计。

## 页面

| 页面 | 地址 | 现有接口 |
|---|---|---|
| 首页书架 | `#/home` | `GET /api/books`，作者信息来自对应图书详情 |
| 搜索与书目 | `#/books?q=搜索词`，统一匹配书名、作者、关键词或完整书号；另有更多精确筛选 | `GET /api/books` |
| 图书详情与套书 | `#/book/{ISBN}` | `GET /api/books/{bookNo}` |
| 登录、注册、退出 | 侧边面板 | 原有 `/api/auth/csrf`、`login`、`register`、`logout`、`me` |
| 购物车与订购 | 购物车抽屉、`#/checkout` | `POST /api/me/orders` |
| 我的账户 | `#/account` | `GET/PUT /api/me/profile`、`GET /api/me/account-entries`、`PUT /api/auth/password` |
| 客户订单 | `#/orders` | `GET /api/me/orders`、详情及取消接口 |
| 店员订单与发货 | `#/orders` | `GET /api/staff/orders`、详情、备货扣款与确认交运接口 |
| 客户与信用 | `#/customers` | 原有客户列表、收款入账及信用调整接口 |
| 询价与答复 | `#/inquiries` | 原有顾客询价和店员答复接口 |
| 供应商管理 | `#/suppliers` | 原有供应商创建、维护、已发布目录和书目匹配接口 |
| 供应商自己的目录 | `#/catalog` | `GET/PUT /api/supplier/catalog` |

顾客、店员及供应商使用同一登录入口，根据后端角色显示业务入口。角色验证仍由后端执行。店员和供应商也可以进入账户设置修改自己的密码，不请求顾客专属资料接口。

匿名访客可以选书，提交订单前需登录顾客账号。登录会保留当前购物车，并继续原来的订购流程。页面会根据当前信用等级显示预计金额，按每册折后价四舍五入到分后乘以数量；最终成交金额由原有后端计算。业务请求编号在一次提交失败后保持不变，用于重试。

## 参考素材与范围

`bookstore-frontend/public/assets/readings/` 保存原站公开提供的样式、字体、图标、插画和 SVG 字标，资源清单见 [readings-assets.json](readings-assets.json)。相关资源的版权归原权利人；素材保持在本地，运行时不请求参考站或 Adobe 服务。

出版资料、库存和价格均来自本地数据库。没有 `cover_url` 时显示带书名和 ISBN 的“封面暂缺”占位，不使用不对应的书籍图片；已有图片加载失败时也采用该占位。界面已全部中文化，中文名称统一为“阅享书店”。首页、导航、登录注册、购物车、面包屑、页脚及错误提示均使用中文；带英文的原站营销图不再出现在页面中，轮播改用可随屏幕缩放的中文文字与书本装饰。带原站字母标记的插画改为中文书本图案。图书原名、作者原始署名及实际账号等业务数据保持原值。

本地数据库的中文书目和业务规则与原站不同，页面的说明文字、筛选项及业务入口据现有接口调整。书评、活动、播客、电子邮件订阅、礼品卡、心愿单、在线支付和物流费用没有对应接口，因此没有实现这些原站功能。店员书目维护、普通入库、缺书登记、采购单与分批到货已有独立页面和实际后端接口，见 [库存采购说明](inventory-procurement.md)；库存变动通过入库或发货业务完成。本版不是对原站全部页面、全部内容和全部功能的逐像素复制。

## 验证

```powershell
cd bookstore-frontend
npm test
npm run build
cd ../bookstore-backend
mvn package
```

`frontend-checks.mjs` 检查页面元素引用、资源存在性、跨源会话与 CSRF、金额精度、折扣舍入、购物车数量限制和角色限制。原有 `scripts/smoke.ps1` 负责在独立 MySQL 实例中检查业务事务。

浏览器检查涵盖：首页、搜索与筛选、缺货图书详情、购物车、顾客登录后继续订购、订单详情、店员客户与信用、供应商目录、供应商书目编辑入口，以及手机尺寸下的导航、筛选和套书组成。浏览器检查不向本地业务库提交收款、扣款、发货或密码变更。

中文化前的页面备份在 `data/backups/frontend-before-chinese/`。

轮播采用 1000 毫秒滑动、5 秒自动播放；书架支持响应式拖动；抽屉采用 400 毫秒展开收回；搜索使用 jQuery 展开，并补充菜单、页头和卡片过渡。系统减少动态效果设置会停用自动播放和装饰动画。原站技术证据链接见独立前端说明。

前端改动后运行 `npm run build` 更新 `dist/`，Java 接口改动后重新打包和启动后端。分离前的页面备份在 `data/backups/frontend-before-separation/`。原前端备份在 `data/backups/frontend-before-readings/`，数据库数据及账号密码保留。

## 分类与书目扩充

当前数据库为 763 种真实书目、16 个大类、37 个细分标签。分类使用现有关键词接口精确匹配。首页多元书架覆盖所有大类，桌面菜单、手机菜单、首页分类区和目录侧栏共享分类注册表；科学、计算机和经管有独立书架。分布、来源与导入验收见 [数据说明](../data/README.md) 和 [分类报告](../data/catalog_balance_report.json)。

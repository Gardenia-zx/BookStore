# 第三方资源说明

本项目为书店数据库课程应用，页面视觉参考 [Readings](https://www.readings.com.au/)。参考站版式设计方为 [TRiC](https://tric.studio/projects/readings/)。本项目不是 Readings 官方网站，与其没有隶属关系。

`bookstore-frontend/public/assets/readings/` 包含用于页面还原与本地展示的样式、字体、插画、图标等资源，来源清单见 [资源列表](bookstore-backend/docs/readings-assets.json)。这些第三方资源的版权和许可归各自权利人所有；本仓库不对它们授予额外使用或再分发许可。中文插画与调整范围见 [前端资源说明](bookstore-backend/docs/readings-frontend.md)。

前后端使用的第三方软件依赖及具体版本记录在 `bookstore-backend/pom.xml`、`bookstore-frontend/package.json` 和 `bookstore-frontend/package-lock.json`。各依赖沿用其自身许可证。

顾客下单的省市区县联动数据使用 [`@vant/area-data`](https://github.com/vant-ui/vant/tree/main/packages/vant-area-data)，采用 MIT 许可证，随前端打包到本地，不在填写地址时请求第三方接口。行政区划以该依赖所收录的数据为准。

图书清单的出版资料与来源链接保存在 `bookstore-backend/data/real_book_catalog.json`，来源和整理规则见 [数据说明](bookstore-backend/data/README.md)。测试库存、供货量与客户账号由本地应用初始化脚本提供，不代表现实书店的业务数据。

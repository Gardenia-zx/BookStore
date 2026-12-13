-- 实验十五：客户、信用、订单、发货和供应商目录。
-- 先执行 bookstore_lab15.sql。本脚本用于在 bookstore 中首次安装这些表。
USE bookstore;

-- 登录账户。客户和供应商分别通过业务表绑定身份，职员用 STAFF 角色。
CREATE TABLE app_account (
    account_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    login_id VARCHAR(64) COLLATE utf8mb4_0900_as_cs NOT NULL COMMENT '网上或内部登录 ID',
    password_hash VARCHAR(255) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    role ENUM('CUSTOMER', 'STAFF', 'SUPPLIER') NOT NULL,
    created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (account_id),
    UNIQUE KEY uq_app_account_login (login_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 折扣百分比表示减免比例。例如 10 表示按原价的 90% 收费。
CREATE TABLE credit_grade (
    grade_no TINYINT UNSIGNED NOT NULL,
    discount_percent TINYINT UNSIGNED NOT NULL,
    overdraft_mode ENUM('NONE', 'LIMITED', 'UNLIMITED') NOT NULL,
    PRIMARY KEY (grade_no),
    CONSTRAINT ck_credit_grade_no CHECK (grade_no BETWEEN 1 AND 5),
    CONSTRAINT ck_credit_grade_discount CHECK (discount_percent <= 100)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

INSERT INTO credit_grade (grade_no, discount_percent, overdraft_mode) VALUES
    (1, 10, 'NONE'),
    (2, 15, 'NONE'),
    (3, 15, 'LIMITED'),
    (4, 20, 'LIMITED'),
    (5, 25, 'UNLIMITED');

-- 余额可以为负，负数表示欠款。发货时按当前信用等级审核。
CREATE TABLE customer (
    customer_id BIGINT UNSIGNED NOT NULL COMMENT '对应登录账户编号',
    customer_name VARCHAR(120) NOT NULL,
    address VARCHAR(512) NOT NULL COMMENT '当前默认收货地址',
    email VARCHAR(254) NULL,
    balance DECIMAL(14, 2) NOT NULL DEFAULT 0,
    grade_no TINYINT UNSIGNED NOT NULL DEFAULT 1,
    credit_limit DECIMAL(14, 2) NULL COMMENT '仅有限透支等级使用，由书店设置',
    PRIMARY KEY (customer_id),
    CONSTRAINT fk_customer_account
        FOREIGN KEY (customer_id) REFERENCES app_account (account_id),
    CONSTRAINT fk_customer_credit_grade
        FOREIGN KEY (grade_no) REFERENCES credit_grade (grade_no),
    CONSTRAINT ck_customer_credit_limit CHECK (credit_limit >= 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 供应商登录绑定。每个供应商在第一版使用一个账号。
CREATE TABLE supplier_account (
    supplier_id BIGINT UNSIGNED NOT NULL,
    account_id BIGINT UNSIGNED NOT NULL,
    PRIMARY KEY (supplier_id),
    UNIQUE KEY uq_supplier_account (account_id),
    CONSTRAINT fk_supplier_account_supplier
        FOREIGN KEY (supplier_id) REFERENCES supplier (supplier_id),
    CONSTRAINT fk_supplier_account_login
        FOREIGN KEY (account_id) REFERENCES app_account (account_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 供应商自己的目录。尚未被书店收录的图书也能发布。
CREATE TABLE supplier_catalog_entry (
    supplier_id BIGINT UNSIGNED NOT NULL,
    supplier_book_no VARCHAR(64) NOT NULL COMMENT '供应商侧图书编号',
    local_book_no VARCHAR(32) NULL COMMENT '可选的书店目录匹配',
    title VARCHAR(255) NOT NULL,
    publisher_name VARCHAR(200) NULL COMMENT '供应商发布的出版社名称',
    offer_price DECIMAL(14, 2) NULL,
    available_qty INT NULL COMMENT '供应商声明的可供数量',
    is_published TINYINT UNSIGNED NOT NULL DEFAULT 1,
    updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6)
        ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (supplier_id, supplier_book_no),
    CONSTRAINT fk_supplier_catalog_supplier
        FOREIGN KEY (supplier_id) REFERENCES supplier (supplier_id),
    CONSTRAINT fk_supplier_catalog_book
        FOREIGN KEY (local_book_no) REFERENCES book (book_no),
    CONSTRAINT ck_supplier_catalog_price CHECK (offer_price >= 0),
    CONSTRAINT ck_supplier_catalog_qty CHECK (available_qty >= 0),
    CONSTRAINT ck_supplier_catalog_published CHECK (is_published IN (0, 1))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 查不到书目时，顾客可以留下询价请求。
CREATE TABLE book_inquiry (
    inquiry_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    customer_id BIGINT UNSIGNED NOT NULL,
    requested_book_no VARCHAR(32) NULL,
    requested_title VARCHAR(255) NULL,
    requested_qty INT NOT NULL DEFAULT 1,
    status ENUM('OPEN', 'QUOTED', 'CLOSED') NOT NULL DEFAULT 'OPEN',
    quoted_unit_price DECIMAL(14, 2) NULL,
    reply_text VARCHAR(1000) NULL,
    created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    replied_at DATETIME(6) NULL,
    PRIMARY KEY (inquiry_id),
    KEY idx_inquiry_customer_time (customer_id, created_at),
    CONSTRAINT fk_inquiry_customer
        FOREIGN KEY (customer_id) REFERENCES customer (customer_id),
    CONSTRAINT ck_inquiry_book_identifier CHECK (
        COALESCE(CHAR_LENGTH(TRIM(requested_book_no)), 0) > 0
        OR COALESCE(CHAR_LENGTH(TRIM(requested_title)), 0) > 0
    ),
    CONSTRAINT ck_inquiry_qty CHECK (requested_qty > 0),
    CONSTRAINT ck_inquiry_price CHECK (quoted_unit_price >= 0),
    CONSTRAINT ck_inquiry_quote CHECK (
        status <> 'QUOTED' OR (quoted_unit_price IS NOT NULL AND replied_at IS NOT NULL)
    )
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 订单状态表示实际发货进度。地址和折扣保留下单时的值。
CREATE TABLE customer_order (
    order_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    customer_id BIGINT UNSIGNED NOT NULL,
    request_no VARCHAR(100) COLLATE utf8mb4_bin NOT NULL COMMENT '同次提交重试沿用',
    status ENUM('OPEN', 'PARTIAL', 'SHIPPED', 'CANCELLED') NOT NULL DEFAULT 'OPEN',
    shipping_address VARCHAR(512) NOT NULL,
    discount_percent TINYINT UNSIGNED NOT NULL,
    ordered_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (order_id),
    UNIQUE KEY uq_customer_order_request (customer_id, request_no),
    KEY idx_customer_order_time (customer_id, ordered_at),
    CONSTRAINT fk_customer_order_customer
        FOREIGN KEY (customer_id) REFERENCES customer (customer_id),
    CONSTRAINT ck_customer_order_discount CHECK (discount_percent <= 100)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 同一订单内同一书号合为一行，成交单价按分保存。
CREATE TABLE customer_order_item (
    order_id BIGINT UNSIGNED NOT NULL,
    book_no VARCHAR(32) NOT NULL,
    ordered_qty INT NOT NULL,
    list_unit_price DECIMAL(10, 2) NOT NULL COMMENT '下单时的原价',
    sale_unit_price DECIMAL(10, 2) NOT NULL COMMENT '下单时的折后单价',
    PRIMARY KEY (order_id, book_no),
    CONSTRAINT fk_customer_order_item_order
        FOREIGN KEY (order_id) REFERENCES customer_order (order_id),
    CONSTRAINT fk_customer_order_item_book
        FOREIGN KEY (book_no) REFERENCES book (book_no),
    CONSTRAINT ck_customer_order_item_qty CHECK (ordered_qty > 0),
    CONSTRAINT ck_customer_order_item_price
        CHECK (sale_unit_price >= 0 AND sale_unit_price <= list_unit_price)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 余额流水保留每次入账或发货扣款的金额及变动后的余额。
CREATE TABLE customer_account_entry (
    entry_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    customer_id BIGINT UNSIGNED NOT NULL,
    business_event_no VARCHAR(100) COLLATE utf8mb4_bin NOT NULL,
    entry_type ENUM('DEPOSIT', 'SHIPMENT_DEBIT') NOT NULL,
    amount_delta DECIMAL(14, 2) NOT NULL,
    balance_after DECIMAL(14, 2) NOT NULL,
    operator_id BIGINT UNSIGNED NOT NULL,
    occurred_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (entry_id),
    UNIQUE KEY uq_customer_account_event (business_event_no),
    KEY idx_customer_account_history (customer_id, occurred_at),
    CONSTRAINT fk_customer_entry_customer
        FOREIGN KEY (customer_id) REFERENCES customer (customer_id),
    CONSTRAINT fk_customer_entry_operator
        FOREIGN KEY (operator_id) REFERENCES app_account (account_id),
    CONSTRAINT ck_customer_entry_amount CHECK (
        (entry_type = 'DEPOSIT' AND amount_delta > 0)
        OR (entry_type = 'SHIPMENT_DEBIT' AND amount_delta < 0)
    )
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- READY 表示已扣款并出库，等待交运。DISPATCHED 表示已确认交运。
CREATE TABLE shipment (
    order_id BIGINT UNSIGNED NOT NULL,
    shipment_no INT UNSIGNED NOT NULL COMMENT '同一订单内的发货批次序号',
    business_event_no VARCHAR(100) COLLATE utf8mb4_bin NOT NULL,
    charge_entry_id BIGINT UNSIGNED NULL COMMENT '金额为零时没有扣款流水',
    status ENUM('READY', 'DISPATCHED') NOT NULL DEFAULT 'READY',
    operator_id BIGINT UNSIGNED NOT NULL,
    prepared_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    dispatched_at DATETIME(6) NULL,
    tracking_no VARCHAR(100) NULL,
    PRIMARY KEY (order_id, shipment_no),
    UNIQUE KEY uq_shipment_event (business_event_no),
    UNIQUE KEY uq_shipment_charge (charge_entry_id),
    CONSTRAINT fk_shipment_order
        FOREIGN KEY (order_id) REFERENCES customer_order (order_id),
    CONSTRAINT fk_shipment_charge
        FOREIGN KEY (charge_entry_id) REFERENCES customer_account_entry (entry_id),
    CONSTRAINT fk_shipment_operator
        FOREIGN KEY (operator_id) REFERENCES app_account (account_id),
    CONSTRAINT ck_shipment_number CHECK (shipment_no > 0),
    CONSTRAINT ck_shipment_dispatched CHECK (
        (status = 'READY' AND dispatched_at IS NULL)
        OR (status = 'DISPATCHED' AND dispatched_at IS NOT NULL)
    )
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

CREATE TABLE shipment_item (
    order_id BIGINT UNSIGNED NOT NULL,
    shipment_no INT UNSIGNED NOT NULL,
    book_no VARCHAR(32) NOT NULL,
    movement_id BIGINT UNSIGNED NOT NULL COMMENT '本批本书对应的出库流水',
    PRIMARY KEY (order_id, shipment_no, book_no),
    UNIQUE KEY uq_shipment_item_movement (movement_id),
    CONSTRAINT fk_shipment_item_shipment
        FOREIGN KEY (order_id, shipment_no) REFERENCES shipment (order_id, shipment_no),
    CONSTRAINT fk_shipment_item_order_item
        FOREIGN KEY (order_id, book_no) REFERENCES customer_order_item (order_id, book_no),
    CONSTRAINT fk_shipment_item_movement
        FOREIGN KEY (movement_id) REFERENCES stock_movement (movement_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- 查询主要走普通 B-tree 索引。包含式模糊查询不增加全文索引。
CREATE INDEX idx_publisher_name ON publisher (publisher_name);
CREATE INDEX idx_book_keyword_text_book ON book_keyword (keyword_text, book_no);

-- 实验十五：供书目录及库存管理
-- 适用版本：MySQL 8.0.16 及以上。
-- 一个书号对应一个供书品种；套书按整套出入库，分册只记录组成。
-- 作者至少一人、套书至少两册等跨表规则由 Java 业务层在事务中检查。
-- 账户表不在本模块内，stock_movement.operator_id 暂不建立外键。

CREATE DATABASE IF NOT EXISTS bookstore
    DEFAULT CHARACTER SET utf8mb4
    DEFAULT COLLATE utf8mb4_0900_ai_ci;

USE bookstore;

-- 1. 出版社
CREATE TABLE publisher (
    publisher_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '出版社编号',
    publisher_name VARCHAR(200) NOT NULL COMMENT '出版社名称',
    PRIMARY KEY (publisher_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '出版社';

-- 2. 作者：姓名允许重名，使用作者编号区分。
CREATE TABLE author (
    author_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '作者编号',
    author_name VARCHAR(100) NOT NULL COMMENT '作者姓名',
    PRIMARY KEY (author_id),
    KEY idx_author_name (author_name)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '作者';

-- 3. 供书商
CREATE TABLE supplier (
    supplier_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '供书商编号',
    supplier_name VARCHAR(200) NOT NULL COMMENT '供书商名称',
    contact_info VARCHAR(255) NULL COMMENT '联系方式，可选',
    PRIMARY KEY (supplier_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '供书商';

-- 4. 供书目录：库存按单册或整套计算，不记录每一本实物的编号。
CREATE TABLE book (
    book_no VARCHAR(32) NOT NULL COMMENT '书号，单册书或整套书的唯一标识',
    title VARCHAR(255) NOT NULL COMMENT '书名或整套书名',
    book_type VARCHAR(10) NOT NULL DEFAULT 'SINGLE' COMMENT 'SINGLE：单册；SET：套书',
    publisher_id BIGINT UNSIGNED NOT NULL COMMENT '出版社编号',
    price DECIMAL(10, 2) NOT NULL COMMENT '当前定价，套书为整套价格',
    contents TEXT NULL COMMENT '章节目录，可选',
    cover_url VARCHAR(1024) NULL COMMENT '封皮图片地址或路径，可选',
    stock_qty INT NOT NULL DEFAULT 0 COMMENT '当前库存，单册按册、套书按套',
    PRIMARY KEY (book_no),
    KEY idx_book_title (title),
    CONSTRAINT fk_book_publisher
        FOREIGN KEY (publisher_id) REFERENCES publisher (publisher_id),
    CONSTRAINT ck_book_type CHECK (book_type IN ('SINGLE', 'SET')),
    CONSTRAINT ck_book_price CHECK (price >= 0),
    CONSTRAINT ck_book_stock CHECK (stock_qty >= 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '供书目录及当前库存';

-- 5. 图书作者：序号 1～4 配合联合主键，保证每书最多四名作者。
CREATE TABLE book_author (
    book_no VARCHAR(32) NOT NULL COMMENT '书号',
    author_order TINYINT UNSIGNED NOT NULL COMMENT '作者署名顺序，1～4',
    author_id BIGINT UNSIGNED NOT NULL COMMENT '作者编号',
    PRIMARY KEY (book_no, author_order),
    CONSTRAINT uq_book_author UNIQUE (book_no, author_id),
    CONSTRAINT fk_book_author_book
        FOREIGN KEY (book_no) REFERENCES book (book_no),
    CONSTRAINT fk_book_author_author
        FOREIGN KEY (author_id) REFERENCES author (author_id),
    CONSTRAINT ck_book_author_order CHECK (author_order BETWEEN 1 AND 4)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '图书作者及署名顺序';

-- 6. 图书关键字：序号只用于限制数量，不表示关键字权重。
CREATE TABLE book_keyword (
    book_no VARCHAR(32) NOT NULL COMMENT '书号',
    keyword_no TINYINT UNSIGNED NOT NULL COMMENT '关键字序号，1～10',
    keyword_text VARCHAR(100) NOT NULL COMMENT '关键字',
    PRIMARY KEY (book_no, keyword_no),
    CONSTRAINT uq_book_keyword UNIQUE (book_no, keyword_text),
    CONSTRAINT fk_book_keyword_book
        FOREIGN KEY (book_no) REFERENCES book (book_no),
    CONSTRAINT ck_book_keyword_no CHECK (keyword_no BETWEEN 1 AND 10)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '图书关键字，每书最多十个';

-- 7. 图书与供书商的多对多关系：没有供书商时不插入关联记录。
CREATE TABLE book_supplier (
    book_no VARCHAR(32) NOT NULL COMMENT '书号',
    supplier_id BIGINT UNSIGNED NOT NULL COMMENT '供书商编号',
    PRIMARY KEY (book_no, supplier_id),
    CONSTRAINT fk_book_supplier_book
        FOREIGN KEY (book_no) REFERENCES book (book_no),
    CONSTRAINT fk_book_supplier_supplier
        FOREIGN KEY (supplier_id) REFERENCES supplier (supplier_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '图书供书商关系';

-- 8. 分册：同一书号下使用分册序号区分不同册。
CREATE TABLE book_volume (
    book_no VARCHAR(32) NOT NULL COMMENT '所属套书的书号',
    volume_no SMALLINT UNSIGNED NOT NULL COMMENT '分册序号，从 1 开始',
    volume_title VARCHAR(255) NOT NULL COMMENT '分册名称',
    PRIMARY KEY (book_no, volume_no),
    CONSTRAINT fk_book_volume_book
        FOREIGN KEY (book_no) REFERENCES book (book_no),
    CONSTRAINT ck_book_volume_no CHECK (volume_no >= 1)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '套书分册组成';

-- 9. 库存变动：同一次动作重试时，沿用相同的业务事件号。
-- 库存扣减、业务记录与本表流水必须在同一个数据库事务中完成。
CREATE TABLE stock_movement (
    movement_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '变动编号',
    business_event_no VARCHAR(100) COLLATE utf8mb4_bin NOT NULL COMMENT '每次图书库存动作的唯一标识',
    book_no VARCHAR(32) NOT NULL COMMENT '书号',
    qty_change INT NOT NULL COMMENT '库存变动量，入库为正、出库为负',
    occurred_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) COMMENT '发生时间',
    operator_id BIGINT UNSIGNED NOT NULL COMMENT '操作人编号，后续关联账户表',
    PRIMARY KEY (movement_id),
    CONSTRAINT uq_stock_movement_event UNIQUE (business_event_no),
    KEY idx_stock_movement_book_time (book_no, occurred_at),
    CONSTRAINT fk_stock_movement_book
        FOREIGN KEY (book_no) REFERENCES book (book_no),
    CONSTRAINT ck_stock_movement_change CHECK (qty_change <> 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT = '库存变动流水';

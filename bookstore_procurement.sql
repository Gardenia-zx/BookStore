-- 实验十五：可选采购表。配合 Java 库存阈值配置使用。
USE bookstore;

-- 1. 缺书登记。一个书号最多有一条待采购或采购中的记录。
CREATE TABLE shortage_record (
    shortage_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    book_no VARCHAR(32) NOT NULL,
    preferred_supplier_id BIGINT UNSIGNED NULL COMMENT '登记时建议的供书商',
    manual_requested_qty INT NOT NULL DEFAULT 0 COMMENT '累计手工登记数量',
    manual_remaining_qty INT NOT NULL DEFAULT 0 COMMENT '尚未满足的手工登记数量',
    status ENUM('PENDING', 'PURCHASING', 'RESOLVED', 'CANCELLED')
        NOT NULL DEFAULT 'PENDING',
    registered_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    closed_at DATETIME(6) NULL COMMENT '解决或撤销的时间',
    active_flag TINYINT GENERATED ALWAYS AS (
        CASE WHEN status IN ('PENDING', 'PURCHASING') THEN 1 ELSE NULL END
    ) VIRTUAL,
    PRIMARY KEY (shortage_id),
    UNIQUE KEY uq_shortage_active_book (book_no, active_flag),
    CONSTRAINT fk_shortage_book
        FOREIGN KEY (book_no) REFERENCES book (book_no),
    CONSTRAINT fk_shortage_preferred_supplier
        FOREIGN KEY (preferred_supplier_id) REFERENCES supplier (supplier_id),
    CONSTRAINT ck_shortage_manual_qty
        CHECK (manual_remaining_qty >= 0
           AND manual_remaining_qty <= manual_requested_qty),
    CONSTRAINT ck_shortage_closed
        CHECK (
            (status IN ('PENDING', 'PURCHASING') AND closed_at IS NULL)
            OR (status = 'RESOLVED' AND closed_at IS NOT NULL
                AND manual_remaining_qty = 0)
            OR (status = 'CANCELLED' AND closed_at IS NOT NULL)
        )
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- 2. 采购单主表。一张采购单对应一家供书商。
CREATE TABLE purchase_order (
    purchase_order_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    supplier_id BIGINT UNSIGNED NOT NULL,
    status ENUM('OPEN', 'PARTIAL', 'RECEIVED', 'CLOSED')
        NOT NULL DEFAULT 'OPEN',
    created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (purchase_order_id),
    CONSTRAINT fk_purchase_order_supplier
        FOREIGN KEY (supplier_id) REFERENCES supplier (supplier_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- 3. 采购明细。一张采购单可包含多条缺书记录。
CREATE TABLE purchase_order_item (
    purchase_order_id BIGINT UNSIGNED NOT NULL,
    shortage_id BIGINT UNSIGNED NOT NULL,
    ordered_qty INT NOT NULL,
    PRIMARY KEY (purchase_order_id, shortage_id),
    CONSTRAINT fk_purchase_item_order
        FOREIGN KEY (purchase_order_id) REFERENCES purchase_order (purchase_order_id),
    CONSTRAINT fk_purchase_item_shortage
        FOREIGN KEY (shortage_id) REFERENCES shortage_record (shortage_id),
    CONSTRAINT ck_purchase_item_qty CHECK (ordered_qty > 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- 4. 到货明细。一条采购明细可分多次到货，每次关联一条库存流水。
CREATE TABLE purchase_receipt (
    movement_id BIGINT UNSIGNED NOT NULL,
    purchase_order_id BIGINT UNSIGNED NOT NULL,
    shortage_id BIGINT UNSIGNED NOT NULL,
    PRIMARY KEY (movement_id),
    CONSTRAINT fk_purchase_receipt_movement
        FOREIGN KEY (movement_id) REFERENCES stock_movement (movement_id),
    CONSTRAINT fk_purchase_receipt_item
        FOREIGN KEY (purchase_order_id, shortage_id)
        REFERENCES purchase_order_item (purchase_order_id, shortage_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

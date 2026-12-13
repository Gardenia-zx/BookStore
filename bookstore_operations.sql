-- 书目维护、入库、缺书与采购增量迁移。先安装三个基础建表脚本。
-- 可重复执行；不重置库存、余额、订单或已有采购数据。
SET NAMES utf8mb4;
USE bookstore;
CREATE TABLE IF NOT EXISTS schema_migration (
    version VARCHAR(60) PRIMARY KEY, applied_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6)
) ENGINE=InnoDB;
DELIMITER $$
DROP PROCEDURE IF EXISTS ops_add_column$$
CREATE PROCEDURE ops_add_column(IN p_table VARCHAR(64), IN p_column VARCHAR(64), IN p_definition TEXT)
BEGIN
    IF NOT EXISTS(SELECT 1 FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME=p_table AND COLUMN_NAME=p_column) THEN
        SET @ops_ddl=CONCAT('ALTER TABLE `',p_table,'` ADD COLUMN `',p_column,'` ',p_definition);
        PREPARE ops_stmt FROM @ops_ddl; EXECUTE ops_stmt; DEALLOCATE PREPARE ops_stmt;
    END IF;
END$$
CALL ops_add_column('book','is_active','BOOLEAN NOT NULL DEFAULT TRUE')$$
CALL ops_add_column('shortage_record','low_stock','BOOLEAN NOT NULL DEFAULT FALSE')$$
CALL ops_add_column('purchase_order','request_no','VARCHAR(100) COLLATE utf8mb4_bin NULL UNIQUE')$$
CALL ops_add_column('purchase_order','request_body','TEXT NULL')$$
CALL ops_add_column('purchase_order','operator_id','BIGINT UNSIGNED NULL')$$
DROP PROCEDURE ops_add_column$$
DELIMITER ;

CREATE TABLE IF NOT EXISTS inventory_policy (
    policy_id TINYINT UNSIGNED PRIMARY KEY,
    min_stock_qty INT NOT NULL,
    updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    CONSTRAINT ck_policy_singleton CHECK(policy_id=1),
    CONSTRAINT ck_policy_threshold CHECK(min_stock_qty>=0)
) ENGINE=InnoDB;
-- 不在迁移中写默认值；应用首次启动使用 application.yml 初始化，后续保留数据库值。
CREATE TABLE IF NOT EXISTS shortage_registration (
    request_no VARCHAR(100) COLLATE utf8mb4_bin PRIMARY KEY,
    shortage_id BIGINT UNSIGNED NOT NULL,
    quantity INT NOT NULL,
    preferred_supplier_id BIGINT UNSIGNED NULL,
    operator_id BIGINT UNSIGNED NOT NULL,
    created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    FOREIGN KEY(shortage_id) REFERENCES shortage_record(shortage_id),
    FOREIGN KEY(preferred_supplier_id) REFERENCES supplier(supplier_id),
    FOREIGN KEY(operator_id) REFERENCES app_account(account_id),
    CONSTRAINT ck_registration_qty CHECK(quantity>0)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS stock_receipt (
    receipt_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    request_no VARCHAR(100) COLLATE utf8mb4_bin NOT NULL UNIQUE,
    request_body TEXT NOT NULL,
    purchase_order_id BIGINT UNSIGNED NULL,
    operator_id BIGINT UNSIGNED NOT NULL,
    created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    FOREIGN KEY(purchase_order_id) REFERENCES purchase_order(purchase_order_id),
    FOREIGN KEY(operator_id) REFERENCES app_account(account_id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS stock_receipt_item (
    receipt_id BIGINT UNSIGNED NOT NULL,
    book_no VARCHAR(32) NOT NULL,
    quantity INT NOT NULL,
    movement_id BIGINT UNSIGNED NOT NULL UNIQUE,
    PRIMARY KEY(receipt_id,book_no),
    FOREIGN KEY(receipt_id) REFERENCES stock_receipt(receipt_id),
    FOREIGN KEY(book_no) REFERENCES book(book_no),
    FOREIGN KEY(movement_id) REFERENCES stock_movement(movement_id),
    CONSTRAINT ck_receipt_qty CHECK(quantity>0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

DELIMITER $$
DROP PROCEDURE IF EXISTS sp_mark_low_stock$$
CREATE PROCEDURE sp_mark_low_stock(IN p_book VARCHAR(32), IN p_stock INT, IN p_active BOOLEAN)
BEGIN
    DECLARE v_min INT DEFAULT 0;
    SELECT COALESCE(MAX(min_stock_qty),0) INTO v_min FROM inventory_policy WHERE policy_id=1;
    IF p_active AND v_min>0 AND p_stock<v_min THEN
        INSERT INTO shortage_record(book_no,low_stock) VALUES(p_book,TRUE)
        ON DUPLICATE KEY UPDATE low_stock=TRUE;
    ELSE
        UPDATE shortage_record SET low_stock=FALSE WHERE book_no=p_book AND active_flag=1;
    END IF;
END$$
DROP TRIGGER IF EXISTS trg_book_low_stock_insert$$
CREATE TRIGGER trg_book_low_stock_insert AFTER INSERT ON book FOR EACH ROW
BEGIN
    CALL sp_mark_low_stock(NEW.book_no,NEW.stock_qty,NEW.is_active);
END$$
DROP TRIGGER IF EXISTS trg_book_low_stock_update$$
CREATE TRIGGER trg_book_low_stock_update AFTER UPDATE ON book FOR EACH ROW
BEGIN
    IF NEW.stock_qty<>OLD.stock_qty OR NEW.is_active<>OLD.is_active THEN
        CALL sp_mark_low_stock(NEW.book_no,NEW.stock_qty,NEW.is_active);
    END IF;
END$$
DELIMITER ;
INSERT IGNORE INTO schema_migration(version) VALUES('20261212-bookstore-operations-v1');

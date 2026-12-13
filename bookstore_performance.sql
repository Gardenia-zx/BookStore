-- Order-query index migration. Install after operations and business views.
SET NAMES utf8mb4;
USE bookstore;
DELIMITER $$
DROP PROCEDURE IF EXISTS perf_install_order_time_index$$
CREATE PROCEDURE perf_install_order_time_index()
BEGIN
    IF NOT EXISTS(SELECT 1 FROM information_schema.STATISTICS
                  WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='customer_order' AND INDEX_NAME='idx_order_time') THEN
        CREATE INDEX idx_order_time ON customer_order(ordered_at);
    END IF;
END$$
CALL perf_install_order_time_index()$$
DROP PROCEDURE perf_install_order_time_index$$
DELIMITER ;
INSERT IGNORE INTO schema_migration(version) VALUES('20261213-bookstore-performance-v1');

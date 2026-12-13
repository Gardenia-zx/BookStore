-- 本地测试账户。保留既有账号、密码和余额；不包含占位图书。
-- 首次建库执行三个建表脚本后运行，再执行 bookstore_real_catalog.sql。
SET NAMES utf8mb4;
USE bookstore;
START TRANSACTION;
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_admin','$argon2id$v=19$m=19456,t=2,p=1$NCthE1sJuHnPNi7vy0ElOA$fX6uotbEyEQmLOogrxgIcPi1WxnzWvxApWh54RRriFY','STAFF'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_admin');
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_customer1','$argon2id$v=19$m=19456,t=2,p=1$+92LBraI/s7uDEVFAT4ReA$EyCp2EGNg1z4nYkIM6w6mY/pNWk5GAU51Y9//6T/cfw','CUSTOMER'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_customer1');
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_customer2','$argon2id$v=19$m=19456,t=2,p=1$u493e+RGedv0LeDQ0kWs0g$anOjLTydulx2bvIVUbduyXteTIZd7WmUULd+fssPa/4','CUSTOMER'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_customer2');
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_customer3','$argon2id$v=19$m=19456,t=2,p=1$GT98oMDvDdJaIYIFrIEk7w$oZjjM4wGn02N/qig2thTE4osSMYykNHRjWtNkk0j9Is','CUSTOMER'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_customer3');
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_customer4','$argon2id$v=19$m=19456,t=2,p=1$tuy94PWd4YuAP2JIXWAjEw$5FPn/8h2HcyrPpkuSWNxxVKYFLkKfcByWDwG66R0pjg','CUSTOMER'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_customer4');
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_customer5','$argon2id$v=19$m=19456,t=2,p=1$uhkU3wRxtG6gFCBi8xcSGA$cODkhTxfCs7jpGSxZwGcrCDjr+7tFJulwpmwgnSdm9E','CUSTOMER'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_customer5');
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_supplier1','$argon2id$v=19$m=19456,t=2,p=1$BWogDquSos5rwpqz90MPag$rt9Q/5GoxbtQCmpQ9giqC3amYt4wDc6k4puJ9N+VF0I','SUPPLIER'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_supplier1');
INSERT INTO app_account(login_id,password_hash,role)
SELECT 'demo_supplier2','$argon2id$v=19$m=19456,t=2,p=1$543Xv9lNGOGGw+k/wxp6iQ$UxgTvJfEt6O7N5OztqEN2d9Fo46J3ziiba5VIU54Dqc','SUPPLIER'
WHERE NOT EXISTS (SELECT 1 FROM app_account WHERE login_id='demo_supplier2');
SET @demo_staff=(SELECT account_id FROM app_account WHERE login_id='demo_admin' AND role='STAFF');


SET @c1=(SELECT account_id FROM app_account WHERE login_id='demo_customer1' AND role='CUSTOMER');
INSERT INTO customer(customer_id,customer_name,address,email,balance,grade_no,credit_limit)
SELECT @c1,'顾客一','本地测试地址 1 号','demo_customer1@example.com',500.00,1,NULL
WHERE NOT EXISTS (SELECT 1 FROM customer WHERE customer_id=@c1);
SET @new_customer=ROW_COUNT();
INSERT INTO customer_account_entry(customer_id,business_event_no,entry_type,amount_delta,balance_after,operator_id)
SELECT @c1,'DEMO:DEPOSIT:V1:demo_customer1','DEPOSIT',500.00,500.00,@demo_staff
WHERE @new_customer=1;

SET @c2=(SELECT account_id FROM app_account WHERE login_id='demo_customer2' AND role='CUSTOMER');
INSERT INTO customer(customer_id,customer_name,address,email,balance,grade_no,credit_limit)
SELECT @c2,'顾客二','本地测试地址 2 号','demo_customer2@example.com',80.00,2,NULL
WHERE NOT EXISTS (SELECT 1 FROM customer WHERE customer_id=@c2);
SET @new_customer=ROW_COUNT();
INSERT INTO customer_account_entry(customer_id,business_event_no,entry_type,amount_delta,balance_after,operator_id)
SELECT @c2,'DEMO:DEPOSIT:V1:demo_customer2','DEPOSIT',80.00,80.00,@demo_staff
WHERE @new_customer=1;

SET @c3=(SELECT account_id FROM app_account WHERE login_id='demo_customer3' AND role='CUSTOMER');
INSERT INTO customer(customer_id,customer_name,address,email,balance,grade_no,credit_limit)
SELECT @c3,'顾客三','本地测试地址 3 号','demo_customer3@example.com',20.00,3,200.00
WHERE NOT EXISTS (SELECT 1 FROM customer WHERE customer_id=@c3);
SET @new_customer=ROW_COUNT();
INSERT INTO customer_account_entry(customer_id,business_event_no,entry_type,amount_delta,balance_after,operator_id)
SELECT @c3,'DEMO:DEPOSIT:V1:demo_customer3','DEPOSIT',20.00,20.00,@demo_staff
WHERE @new_customer=1;

SET @c4=(SELECT account_id FROM app_account WHERE login_id='demo_customer4' AND role='CUSTOMER');
INSERT INTO customer(customer_id,customer_name,address,email,balance,grade_no,credit_limit)
SELECT @c4,'顾客四','本地测试地址 4 号','demo_customer4@example.com',0.00,4,500.00
WHERE NOT EXISTS (SELECT 1 FROM customer WHERE customer_id=@c4);
SET @new_customer=ROW_COUNT();

SET @c5=(SELECT account_id FROM app_account WHERE login_id='demo_customer5' AND role='CUSTOMER');
INSERT INTO customer(customer_id,customer_name,address,email,balance,grade_no,credit_limit)
SELECT @c5,'顾客五','本地测试地址 5 号','demo_customer5@example.com',0.00,5,NULL
WHERE NOT EXISTS (SELECT 1 FROM customer WHERE customer_id=@c5);
SET @new_customer=ROW_COUNT();

SET @supplier_account=(SELECT account_id FROM app_account WHERE login_id='demo_supplier1' AND role='SUPPLIER');
INSERT INTO supplier(supplier_name,contact_info)
SELECT '文汇供书商','demo_supplier1@example.com'
WHERE NOT EXISTS (SELECT 1 FROM supplier_account WHERE account_id=@supplier_account);
SET @new_supplier=ROW_COUNT();
SET @s1=IF(@new_supplier=1,LAST_INSERT_ID(),(SELECT supplier_id FROM supplier_account WHERE account_id=@supplier_account));
INSERT INTO supplier_account(supplier_id,account_id) SELECT @s1,@supplier_account WHERE @new_supplier=1;

SET @supplier_account=(SELECT account_id FROM app_account WHERE login_id='demo_supplier2' AND role='SUPPLIER');
INSERT INTO supplier(supplier_name,contact_info)
SELECT '新知供书商','demo_supplier2@example.com'
WHERE NOT EXISTS (SELECT 1 FROM supplier_account WHERE account_id=@supplier_account);
SET @new_supplier=ROW_COUNT();
SET @s2=IF(@new_supplier=1,LAST_INSERT_ID(),(SELECT supplier_id FROM supplier_account WHERE account_id=@supplier_account));
INSERT INTO supplier_account(supplier_id,account_id) SELECT @s2,@supplier_account WHERE @new_supplier=1;


COMMIT;

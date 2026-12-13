# 由 smoke.ps1 在隔离 MySQL 中调用；复用登录、SQL 与断言帮助函数。
function ReceiptBody($request,$book,$qty) { return @{requestNo=$request;items=@(@{bookNo=$book;quantity=$qty})} }
function PurchaseBody($request,$shortage,$qty) { return @{requestNo=$request;supplierId=$supplier.supplierId;items=@(@{shortageId=$shortage;quantity=$qty})} }
function OperationsRace($path,$firstBody,$secondBody) {
    $requests=@(@{Client=$staff;Body=$firstBody},@{Client=$staff2;Body=$secondBody})
    $results=$requests | ForEach-Object -Parallel {
        $client=$_.Client
        $response=Invoke-WebRequest -Uri "$using:url$using:path" -Method Post -WebSession $client.Session -Headers @{$client.Header=$client.Token;Origin='http://127.0.0.1:5173'} -Body (ConvertTo-Json -InputObject $_.Body -Depth 8 -Compress) -ContentType 'application/json; charset=utf-8' -NoProxy -SkipHttpErrorCheck -TimeoutSec 12
        [int]$response.StatusCode
    } -ThrottleLimit 2
    return ($results | Sort-Object) -join ','
}

$book=@{bookNo='OPS-SET';title='事务测试套书';publisherName='测试出版社';price=25.50;bookType='SET';authors=@(@{name='事务作者甲'},@{name='事务作者乙'});keywords=@('数据库','事务');volumes=@('上册','下册');contents='测试目录';coverUrl=$null}
$null=Api Post '/api/staff/books' $book $alice.Client 403
$saved=Api Post '/api/staff/books' $book $staff 201
Check ($saved.authors.Count -eq 2 -and $saved.volumes.Count -eq 2 -and $saved.book.stock_qty -eq 0) 'catalog create writes ordered authors, keywords, volumes and zero stock'
Check ((Sql "USE bookstore; SELECT COUNT(*) FROM shortage_record WHERE book_no='OPS-SET' AND active_flag=1 AND low_stock=1;") -eq '1') 'book insert trigger registers low stock immediately'
$null=Api Post '/api/staff/books' $book $staff 409
$bad=$book.Clone();$bad.bookNo='OPS-INVALID';$bad.authors=@(@{name='事务回滚作者'},@{name='事务回滚作者'})
$null=Api Post '/api/staff/books' $bad $staff 400
Check ((Sql "USE bookstore; SELECT (SELECT COUNT(*) FROM book WHERE book_no='OPS-INVALID')+(SELECT COUNT(*) FROM author WHERE author_name='事务回滚作者');") -eq '0') 'invalid relationship rolls back newly created author and book'
$bad=$book.Clone();$bad.bookNo='OPS-ONE';$bad.volumes=@('只有一册')
$null=Api Post '/api/staff/books' $bad $staff 400
$book.title='事务测试套书修订';$null=Api Put '/api/staff/books/OPS-SET' $book $staff 200
$null=Api Put '/api/staff/books/OPS-SET/availability' @{active=$false} $staff 200
$null=Api Get '/api/books/OPS-SET' $null $null 404
$null=Api Post '/api/me/orders' @{requestNo='inactive';shippingAddress='test';items=@(@{bookNo='OPS-SET';quantity=1})} $alice.Client 404
$null=Api Put '/api/staff/books/OPS-SET/availability' @{active=$true} $staff 200
Check ((Api Get '/api/staff/books/OPS-SET' $null $staff 200).book.title -eq $book.title) 'edit, deactivate, reactivate and inactive ordering guard'
$oldOrder=Order $alice 'ops-price-before' 'OPS-SET' 1
$book.price=30.25;$null=Api Put '/api/staff/books/OPS-SET' $book $staff 200
$newOrder=Order $alice 'ops-price-after' 'OPS-SET' 1
Check ((Sql "USE bookstore; SELECT list_unit_price FROM customer_order_item WHERE order_id=$oldOrder;") -eq '25.50' -and (Sql "USE bookstore; SELECT list_unit_price FROM customer_order_item WHERE order_id=$newOrder;") -eq '30.25') 'catalog repricing preserves historical order snapshots'
$null=Api Put '/api/staff/books/OPS-SET/availability' @{} $staff 400
$null=Api Put '/api/staff/inventory/policy' @{} $staff 400

$first=ReceiptBody 'ops-in-1' 'OPS-SET' 5
$r=Api Post '/api/staff/inventory/receipts' $first $staff 200
$again=Api Post '/api/staff/inventory/receipts' $first $staff 200
Check ($r.receipt.receipt_id -eq $again.receipt.receipt_id -and (Api Get '/api/staff/books/OPS-SET' $null $staff 200).book.stock_qty -eq 5) 'manual receipt retry adds stock and ledger once'
$null=Api Post '/api/staff/inventory/receipts' (ReceiptBody 'ops-in-1' 'OPS-SET' 6) $staff 409
$bad=$book.Clone();$bad.bookType='SINGLE';$bad.volumes=@();$null=Api Put '/api/staff/books/OPS-SET' $bad $staff 409
Check ((Api Get '/api/staff/inventory/receipts' $null $staff 200).Count -eq 1) 'receipt history and immutable stock unit after inventory use'
Check ((Api Get '/api/staff/inventory/movements?bookNo=' $null $staff 200).Count -gt 0) 'blank movement filter lists all stock movements'

# 阈值变化立即扫描旧库存；触发器覆盖直接 SQL 和新增书目，不创建重复活动记录。
$null=Api Put '/api/staff/inventory/policy' @{minStockQty=7} $staff 200
Sql "USE bookstore; UPDATE book SET stock_qty=4 WHERE book_no='OPS-SET'; UPDATE book SET stock_qty=3 WHERE book_no='OPS-SET';" | Out-Null
Check ((Sql "USE bookstore; SELECT COUNT(*) FROM shortage_record WHERE book_no='OPS-SET' AND active_flag=1 AND low_stock=1;") -eq '1') 'threshold rescan and repeated SQL stock reductions keep one active shortage'
$null=Api Put '/api/staff/inventory/policy' @{minStockQty=0} $staff 200
Check ((Sql "USE bookstore; SELECT COUNT(*) FROM shortage_record WHERE book_no='OPS-SET' AND active_flag=1;") -eq '0') 'zero threshold closes automatic-only shortage history without deletion'

$reg=@{requestNo='ops-lack';bookNo='OPS-SET';quantity=10;supplierId=$supplier.supplierId}
$s=Api Post '/api/staff/shortages' $reg $staff 200
$null=Api Post '/api/staff/shortages' $reg $staff 200
$changed=$reg.Clone();$changed.quantity=11;$null=Api Post '/api/staff/shortages' $changed $staff 409
Check ((Sql "USE bookstore; SELECT manual_remaining_qty FROM shortage_record WHERE shortage_id=$($s.shortage_id);") -eq '10') 'manual shortage registration retry does not accumulate twice'
$null=Api Put "/api/staff/shortages/$($s.shortage_id)" @{remainingQty=12;supplierId=$supplier.supplierId} $staff 200
$null=Api Put "/api/staff/shortages/$($s.shortage_id)" @{remainingQty=10;supplierId=$supplier.supplierId} $staff 200
$po=Api Post '/api/staff/purchases' (PurchaseBody 'ops-po' $s.shortage_id 10) $staff 200
$poId=$po.purchase.purchase_order_id
Check ((Api Post '/api/staff/purchases' (PurchaseBody 'ops-po' $s.shortage_id 10) $staff 200).purchase.purchase_order_id -eq $poId) 'purchase submission retry returns original order'
$null=Api Post '/api/staff/purchases' (PurchaseBody 'ops-po-other' $s.shortage_id 1) $staff 409
$null=Api Put "/api/staff/shortages/$($s.shortage_id)" @{remainingQty=9} $staff 409
$null=Api Put '/api/staff/books/OPS-SET/availability' @{active=$false} $staff 409
$null=Api Post "/api/staff/purchases/$poId/receipts" (ReceiptBody 'ops-arrive-1' 'OPS-SET' 6) $staff 200
$null=Api Post "/api/staff/purchases/$poId/receipts" (ReceiptBody 'ops-arrive-1' 'OPS-SET' 6) $staff 200
$partial=Api Get "/api/staff/purchases/$poId" $null $staff 200
Check ($partial.purchase.status -eq 'PARTIAL' -and $partial.items[0].received_qty -eq 6 -and (Sql "USE bookstore; SELECT manual_remaining_qty FROM shortage_record WHERE shortage_id=$($s.shortage_id);") -eq '4') 'partial receipt preserves outstanding purchase and manual demand'
$null=Api Post "/api/staff/purchases/$poId/receipts" (ReceiptBody 'ops-arrive-too-many' 'OPS-SET' 5) $staff 409
$null=Api Post "/api/staff/purchases/$poId/receipts" (ReceiptBody 'ops-arrive-1' 'OPS-SET' 4) $staff 409
$null=Api Post "/api/staff/purchases/$poId/receipts" (ReceiptBody 'ops-arrive-2' 'OPS-SET' 4) $staff 200
Check ((Api Get "/api/staff/purchases/$poId" $null $staff 200).purchase.status -eq 'RECEIVED' -and (Sql "USE bookstore; SELECT status FROM shortage_record WHERE shortage_id=$($s.shortage_id);") -eq 'RESOLVED') 'final arrival resolves purchase and shortage atomically'
$null=Api Post "/api/staff/purchases/$poId/receipts" (ReceiptBody 'ops-arrive-2' 'OPS-SET' 4) $staff 200

$reg.requestNo='ops-race-lack';$s2=Api Post '/api/staff/shortages' $reg $staff 200
Check ((OperationsRace '/api/staff/purchases' (PurchaseBody 'ops-po-race-a' $s2.shortage_id 10) (PurchaseBody 'ops-po-race-b' $s2.shortage_id 10)) -eq '200,409') 'concurrent purchase creation cannot cover the same demand twice'
$raceId=Sql "USE bookstore; SELECT purchase_order_id FROM purchase_order_item WHERE shortage_id=$($s2.shortage_id);"
Check ((OperationsRace "/api/staff/purchases/$raceId/receipts" (ReceiptBody 'ops-arrive-race-a' 'OPS-SET' 6) (ReceiptBody 'ops-arrive-race-b' 'OPS-SET' 6)) -eq '200,409') 'concurrent arrivals cannot exceed remaining purchase quantity'
Check ((Api Get "/api/staff/purchases/$raceId" $null $staff 200).items[0].received_qty -eq 6) 'arrival race posts only the successful receipt'
$null=Api Post "/api/staff/purchases/$raceId/close" $null $staff 200
Check ((Sql "USE bookstore; SELECT CONCAT(status,':',manual_remaining_qty) FROM shortage_record WHERE shortage_id=$($s2.shortage_id);") -eq 'PENDING:4') 'closing partial purchase restores unfulfilled shortage'
$null=Api Post "/api/staff/purchases/$raceId/receipts" (ReceiptBody 'ops-after-close' 'OPS-SET' 1) $staff 409
$null=Api Post "/api/staff/shortages/$($s2.shortage_id)/cancel" $null $staff 200
Check ((Sql "USE bookstore; SELECT CONCAT(status,':',manual_remaining_qty) FROM shortage_record WHERE shortage_id=$($s2.shortage_id);") -eq 'CANCELLED:0') 'manual shortage cancellation retains closed history'

# 库存已修改后故意制造流水唯一键冲突，验证整批凭证、库存、缺书状态全部回滚。
$before=Sql "USE bookstore; SELECT stock_qty FROM book WHERE book_no='OPS-SET';"
Sql "USE bookstore; INSERT INTO stock_movement(business_event_no,book_no,qty_change,operator_id) SELECT 'IN:ops-forced-fail:1','OPS-SET',1,account_id FROM app_account WHERE login_id='smoke_staff';" | Out-Null
$null=Api Post '/api/staff/inventory/receipts' (ReceiptBody 'ops-forced-fail' 'OPS-SET' 1) $staff 409
Check ((Sql "USE bookstore; SELECT stock_qty FROM book WHERE book_no='OPS-SET';") -eq $before -and (Sql "USE bookstore; SELECT COUNT(*) FROM stock_receipt WHERE request_no='ops-forced-fail';") -eq '0') 'receipt failure after stock update rolls back inventory and receipt header'

# 一批两书：后一行失败，前一行库存和流水也回滚。
$beforeA=Sql "USE bookstore; SELECT stock_qty FROM book WHERE book_no='LAB-100';"
Sql "USE bookstore; INSERT INTO stock_movement(business_event_no,book_no,qty_change,operator_id) SELECT 'IN:ops-multi-fail:2','OPS-SET',1,account_id FROM app_account WHERE login_id='smoke_staff';" | Out-Null
$null=Api Post '/api/staff/inventory/receipts' @{requestNo='ops-multi-fail';items=@(@{bookNo='LAB-100';quantity=2},@{bookNo='OPS-SET';quantity=1})} $staff 409
Check ((Sql "USE bookstore; SELECT stock_qty FROM book WHERE book_no='LAB-100';") -eq $beforeA -and (Sql "USE bookstore; SELECT COUNT(*) FROM stock_movement WHERE business_event_no='IN:ops-multi-fail:1';") -eq '0') 'later line failure rolls back every line of a multi-book receipt'

# 自动需求取消后仍保留；停用和重新启用会正确重新评估。
$null=Api Put '/api/staff/inventory/policy' @{minStockQty=100} $staff 200
$active=Sql "USE bookstore; SELECT shortage_id FROM shortage_record WHERE book_no='OPS-SET' AND active_flag=1;"
$null=Api Post "/api/staff/shortages/$active/cancel" $null $staff 200
Check ((Sql "USE bookstore; SELECT CONCAT(status,':',low_stock) FROM shortage_record WHERE shortage_id=$active;") -eq 'PENDING:1') 'cancelling manual demand cannot suppress the automatic low stock signal'
$null=Api Put '/api/staff/inventory/policy' @{minStockQty=2} $staff 200
$history=Api Get '/api/staff/shortages?status=RESOLVED&size=100' $null $staff 200
Check (@($history | Where-Object { $_.available_qty -ne 0 -or $_.needed_qty -ne 0 }).Count -eq 0) 'closed shortages never advertise a new purchasable quantity'
Check ((OperationsRace '/api/staff/inventory/receipts' (ReceiptBody 'ops-same-batch' 'OPS-SET' 1) (ReceiptBody 'ops-same-batch' 'OPS-SET' 1)) -eq '200,200') 'concurrent identical arrival retries both return the original receipt'
Check ((Sql "USE bookstore; SELECT COUNT(*) FROM stock_movement WHERE business_event_no='IN:ops-same-batch:1';") -eq '1') 'concurrent identical arrival creates exactly one stock movement'
$before=Sql "USE bookstore; SELECT stock_qty FROM book WHERE book_no='OPS-SET';"

# 采购到货在更新库存后失败，采购、人工剩余量和到货关联也一起回滚。
$reg.requestNo='ops-purchase-fail-lack';$reg.quantity=2
$failureShortage=Api Post '/api/staff/shortages' $reg $staff 200
$failurePurchase=Api Post '/api/staff/purchases' (PurchaseBody 'ops-purchase-fail-po' $failureShortage.shortage_id 2) $staff 200
$failureId=$failurePurchase.purchase.purchase_order_id
Sql "USE bookstore; INSERT INTO stock_movement(business_event_no,book_no,qty_change,operator_id) SELECT 'IN:ops-purchase-fail:1','OPS-SET',1,account_id FROM app_account WHERE login_id='smoke_staff';" | Out-Null
$null=Api Post "/api/staff/purchases/$failureId/receipts" (ReceiptBody 'ops-purchase-fail' 'OPS-SET' 1) $staff 409
Check ((Api Get "/api/staff/purchases/$failureId" $null $staff 200).purchase.status -eq 'OPEN' -and (Sql "USE bookstore; SELECT manual_remaining_qty FROM shortage_record WHERE shortage_id=$($failureShortage.shortage_id);") -eq '2' -and (Sql "USE bookstore; SELECT COUNT(*) FROM purchase_receipt WHERE purchase_order_id=$failureId;") -eq '0' -and (Sql "USE bookstore; SELECT stock_qty FROM book WHERE book_no='OPS-SET';") -eq $before) 'failed purchase arrival rolls back stock, receipt, purchase and shortage together'
$null=Api Post "/api/staff/purchases/$failureId/close" $null $staff 200
$null=Api Post "/api/staff/shortages/$($failureShortage.shortage_id)/cancel" $null $staff 200
Sql (Get-Content -LiteralPath (Join-Path $root 'bookstore_operations.sql') -Raw -Encoding utf8) | Out-Null
Check ((Sql "USE bookstore; SELECT min_stock_qty FROM inventory_policy WHERE policy_id=1;") -eq '2' -and (Sql "USE bookstore; SELECT stock_qty FROM book WHERE book_no='OPS-SET';") -eq $before) 'incremental schema migration is repeatable and preserves inventory and policy'

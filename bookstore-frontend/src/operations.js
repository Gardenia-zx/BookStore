export function createOperations(h) {
  const {api,state,element,button,action,table,pagination,bindForm,perform,money,date,key,changeView}=h;
  const $=id=>document.getElementById(id);
  const enc=value=>encodeURIComponent(String(value));
  const title={PENDING:'待处理',PURCHASING:'采购中',RESOLVED:'已解决',CANCELLED:'已取消',OPEN:'待到货',PARTIAL:'部分到货',RECEIVED:'全部到货',CLOSED:'已关闭'};
  let metadata=null,editing=null,purchase=null,shortage=null;
  const selected=new Map();
  const arrivalKeys=new Map();
  const requests={manual:key('in'),register:key('lack'),purchase:key('po'),arrival:key('arrival')};
  const loaders={ 'books-admin':loadBooks,stock:loadStock,shortages:loadShortages,purchases:loadPurchases };
  async function meta(refresh=false) {
    if(!metadata || refresh) metadata=await api('GET','/api/staff/books/metadata');
    const authors=$('ops-authors');authors.replaceChildren();
    for(const a of metadata.authors) { const option=element('option');option.value=a.author_name+' · #'+a.author_id;authors.append(option); }
    const publishers=$('ops-publishers');publishers.replaceChildren();
    for(const p of metadata.publishers) { const option=element('option');option.value=p.publisher_name;publishers.append(option); }
    for(const id of ['shortage-supplier','po-supplier']) {
      const select=$(id),value=select.value;select.replaceChildren();
      const blank=element('option',id==='po-supplier'?'选择本单供书商':'暂不指定');blank.value='';select.append(blank);
      for(const s of metadata.suppliers) { const option=element('option',s.supplier_name);option.value=s.supplier_id;select.append(option); }
      select.value=value;
    }
  }
  async function page(name,path,target,columns,actions) {
    const rows=await api('GET',path+(path.includes('?')?'&':'?')+'page='+(state.pages[name]||0)+'&size=20');
    table($(target),columns,rows,actions);pagination($(target),name,rows.length,loaders[name]);return rows;
  }
  function clearBook() {
    editing=null;$('book-maintain').reset();$('maintain-no').readOnly=false;$('book-editor-heading').textContent='建立新书目';
  }
  async function editBook(no) {
    await meta();const detail=await api('GET','/api/staff/books/'+enc(no)),b=detail.book,form=$('book-maintain');editing=no;
    for(const [name,value] of Object.entries({bookNo:b.book_no,title:b.title,publisherName:b.publisher_name,price:b.price,bookType:b.book_type,contents:b.contents,coverUrl:b.cover_url})) form.elements[name].value=value??'';
    for(let i=0;i<4;i++) form.elements['author'+(i+1)].value=detail.authors[i]?detail.authors[i].author_name+' · #'+detail.authors[i].author_id:'';
    form.elements.keywords.value=detail.keywords.join('\n');form.elements.volumes.value=detail.volumes.map(v=>v.volume_title).join('\n');
    $('maintain-no').readOnly=true;$('book-editor-heading').textContent='编辑书目：'+b.title;form.scrollIntoView({block:'start',behavior:'smooth'});form.elements.title.focus({preventScroll:true});
  }
  async function loadBooks() {
    await meta(true);
    await page('books-admin','/api/staff/books?q='+enc($('staff-book-query').value),'staff-book-list',[
      ['书号','book_no'],['书名','title'],['出版社','publisher_name'],['定价',r=>money(r.price)],['库存','stock_qty'],['计量',r=>r.book_type==='SET'?'整套':'册'],['状态',r=>r.is_active?'在售':'已停用']
    ],r=>[action('编辑','书目已载入',()=>editBook(r.book_no)),action(r.is_active?'停用':'启用','书目状态已更新',async()=>{
      await api('PUT','/api/staff/books/'+enc(r.book_no)+'/availability',{active:!r.is_active});await loadBooks();
    })]);
  }
  function addLine(container,book='',quantity=1) {
    const row=element('div',null,'receipt-line');
    const no=element('input');Object.assign(no,{required:true,maxLength:32,value:book,placeholder:'完整书号'});no.name='bookNo';no.setAttribute('aria-label','入库书号');
    const qty=element('input');Object.assign(qty,{type:'number',min:'1',max:'1000000',step:'1',required:true,value:quantity});qty.name='quantity';qty.setAttribute('aria-label','入库数量');
    row.append(no,qty,button('移除',()=>{row.remove();if(!container.children.length)addLine(container);}));container.append(row);
  }
  function lines(container) { return [...container.children].map(row=>({bookNo:row.querySelector('[name=bookNo]').value.trim(),quantity:Number(row.querySelector('[name=quantity]').value)})); }
  async function showReceipt(id) {
    const detail=await api('GET','/api/staff/inventory/receipts/'+id);$('receipt-details').hidden=false;
    $('receipt-heading').textContent='入库凭证 '+id+' · '+date(detail.receipt.created_at);
    table($('receipt-items'),[['书号','book_no'],['书名','title'],['入库数量','quantity']],detail.items);
  }
  async function loadStock() {
    const p=await api('GET','/api/staff/inventory/policy');$('policy-form').elements.minStockQty.value=p.min_stock_qty;
    await page('stock','/api/staff/inventory/receipts','receipt-list',[
      ['凭证号','receipt_id'],['采购单',r=>r.purchase_order_id??'普通入库'],['时间',r=>date(r.created_at)]
    ],r=>[action('查看明细','入库明细已载入',()=>showReceipt(r.receipt_id))]);
    await loadMovements();
  }
  async function loadMovements() {
    const rows=await api('GET','/api/staff/inventory/movements?bookNo='+enc($('movement-book').value.trim())+'&size=100');
    table($('movement-list'),[['流水号','movement_id'],['书名','title'],['书号','book_no'],['变动',r=>(r.qty_change>0?'+':'')+r.qty_change],['时间',r=>date(r.occurred_at)]],rows);
    $('movement-caption').textContent='显示最近 '+rows.length+' 条流水，可按完整书号筛选。';
  }
  function resetShortage() { shortage=null;$('shortage-form').reset();$('shortage-form').elements.quantity.min='1';$('shortage-form').elements.bookNo.readOnly=false;$('shortage-editor-heading').textContent='人工缺书登记'; }
  function chooseShortage(row) {
    if(selected.has(row.shortage_id)) selected.delete(row.shortage_id);else selected.set(row.shortage_id,{...row,quantity:Number(row.available_qty)});
    renderSelection();
  }
  function renderSelection() {
    table($('po-selection'),[['书名','title'],['缺书编号','shortage_id'],['本次采购数量',r=>{
      const input=element('input');Object.assign(input,{type:'number',min:'1',max:String(r.available_qty),step:'1',value:r.quantity,required:true});input.setAttribute('aria-label',r.title+'采购数量');input.addEventListener('input',()=>r.quantity=Number(input.value));return input;
    }]], [...selected.values()],r=>[button('移除',()=>{selected.delete(r.shortage_id);renderSelection();})]);
  }
  async function loadShortages() {
    await meta(true);const p=await api('GET','/api/staff/inventory/policy');$('shortage-policy-label').textContent='最低库存 '+p.min_stock_qty+'；待补数量取人工剩余需求与库存缺口的较大值。';
    await page('shortages','/api/staff/shortages?status='+enc($('shortage-filter').value),'shortage-list',[
      ['编号','shortage_id'],['书名','title'],['库存','stock_qty'],['低库存',r=>r.low_stock?'是':'否'],['人工待补','manual_remaining_qty'],['待到货','open_qty'],['可采购','available_qty'],['状态',r=>title[r.status]],['登记时间',r=>date(r.registered_at)]
    ],r=>{
      const actions=[];
      if(r.available_qty>0 && ['PENDING','PURCHASING'].includes(r.status)) actions.push(button(selected.has(r.shortage_id)?'已选 / 取消':'加入采购',()=>{chooseShortage(r);perform('采购选择已更新',loadShortages);}));
      if(r.status==='PENDING') {
        actions.push(button('修改人工需求',()=>{
          shortage=r.shortage_id;const f=$('shortage-form');f.elements.bookNo.value=r.book_no;f.elements.bookNo.readOnly=true;f.elements.quantity.value=r.manual_remaining_qty;f.elements.quantity.min='0';f.elements.supplierId.value=r.preferred_supplier_id??'';
          $('shortage-editor-heading').textContent='修改人工待补数量 · '+r.title;f.scrollIntoView({behavior:'smooth',block:'start'});
        }));
        actions.push(action('取消人工需求','人工需求已取消；低库存需求仍会保留',async()=>{await api('POST','/api/staff/shortages/'+r.shortage_id+'/cancel');await loadShortages();}));
      }
      return actions;
    });
  }
  async function loadPurchases() {
    const filter=$('purchase-filter').value;
    await page('purchases','/api/staff/purchases'+(filter?'?status='+enc(filter):''),'purchase-list',[
      ['采购单号','purchase_order_id'],['供书商','supplier_name'],['状态',r=>title[r.status]],['创建时间',r=>date(r.created_at)]
    ],r=>[action('查看 / 到货','采购明细已载入',()=>showPurchase(r.purchase_order_id))]);
  }
  async function showPurchase(id) {
    const detail=await api('GET','/api/staff/purchases/'+id);purchase=id;
    if(!arrivalKeys.has(id)) arrivalKeys.set(id,key('arrival'));
    requests.arrival=arrivalKeys.get(id);const open=['OPEN','PARTIAL'].includes(detail.purchase.status);
    $('purchase-details').hidden=false;$('purchase-heading').textContent='采购单 '+id+' · '+detail.purchase.supplier_name+' · '+title[detail.purchase.status];
    const fields=$('arrival-lines');fields.replaceChildren();
    for(const r of detail.items) {
      const label=element('label',r.title+'（'+r.book_no+'） · 已到 '+r.received_qty+' / '+r.ordered_qty);label.className='arrival-line';
      const input=element('input');Object.assign(input,{type:'number',min:'0',max:String(r.ordered_qty-r.received_qty),step:'1',required:true,value:'0',disabled:!open});input.dataset.bookNo=r.book_no;input.setAttribute('aria-label',r.title+'本批到货数量');label.append(input);fields.append(label);
    }
    $('arrival-submit').disabled=!open;$('purchase-close').disabled=!open;$('purchase-details').scrollIntoView({behavior:'smooth',block:'start'});
  }
  bindForm('staff-book-search','书目列表已更新',async()=>{state.pages['books-admin']=0;await loadBooks();});
  bindForm('book-maintain','书目已保存',async(data)=>{
    const authors=[];
    for(let i=1;i<=4;i++) {
      const value=data['author'+i].trim();if(!value) continue;
      const match=metadata.authors.find(a=>a.author_name+' · #'+a.author_id===value);
      authors.push(match?{id:match.author_id,name:match.author_name}:{name:value});
    }
    const split=value=>value.split(/\r?\n/).map(s=>s.trim()).filter(Boolean);
    const payload={bookNo:data.bookNo.trim(),title:data.title.trim(),publisherName:data.publisherName.trim(),price:Number(data.price),bookType:data.bookType,authors,keywords:split(data.keywords),volumes:split(data.volumes),contents:data.contents||null,coverUrl:data.coverUrl||null};
    await api(editing?'PUT':'POST','/api/staff/books'+(editing?'/'+enc(editing):''),payload);metadata=null;clearBook();await loadBooks();
  });
  $('book-new').addEventListener('click',clearBook);
  $('receipt-add-line').addEventListener('click',()=>addLine($('manual-receipt-lines')));
  bindForm('manual-receipt','本批书籍已入库',async()=>{
    const result=await api('POST','/api/staff/inventory/receipts',{requestNo:requests.manual,items:lines($('manual-receipt-lines'))});requests.manual=key('in');
    $('manual-receipt-lines').replaceChildren();addLine($('manual-receipt-lines'));await loadStock();await showReceipt(result.receipt.receipt_id);
  });
  bindForm('policy-form','库存阈值已更新，全部书目已重新检查',async data=>{await api('PUT','/api/staff/inventory/policy',{minStockQty:Number(data.minStockQty)});await loadStock();});
  bindForm('movement-search','库存流水已更新',loadMovements);
  bindForm('shortage-form','缺书记录已保存',async data=>{
    const supplierId=data.supplierId?Number(data.supplierId):null;
    if(shortage) await api('PUT','/api/staff/shortages/'+shortage,{remainingQty:Number(data.quantity),supplierId});
    else await api('POST','/api/staff/shortages',{requestNo:requests.register,bookNo:data.bookNo.trim(),quantity:Number(data.quantity),supplierId});
    requests.register=key('lack');resetShortage();await loadShortages();
  });
  $('shortage-new').addEventListener('click',()=>{resetShortage();$('shortage-form').elements.quantity.min='1';});
  $('shortage-filter').addEventListener('change',()=>{state.pages.shortages=0;perform('缺书列表已更新',loadShortages);});
  bindForm('purchase-create','采购单已创建',async data=>{
    if(!selected.size) throw new Error('请先从缺书列表选择需要采购的书籍。');
    const result=await api('POST','/api/staff/purchases',{requestNo:requests.purchase,supplierId:Number(data.supplierId),items:[...selected.values()].map(r=>({shortageId:r.shortage_id,quantity:r.quantity}))});
    requests.purchase=key('po');selected.clear();renderSelection();changeView('purchases',false);await loadPurchases();await showPurchase(result.purchase.purchase_order_id);
  });
  $('purchase-filter').addEventListener('change',()=>{state.pages.purchases=0;perform('采购列表已更新',loadPurchases);});
  bindForm('arrival-form','本批到货已入库',async()=>{
    const items=[...$('arrival-lines').querySelectorAll('input')].filter(i=>Number(i.value)>0).map(i=>({bookNo:i.dataset.bookNo,quantity:Number(i.value)}));
    if(!items.length) throw new Error('请填写至少一本书的本批到货数量。');
    await api('POST','/api/staff/purchases/'+purchase+'/receipts',{requestNo:requests.arrival,items});arrivalKeys.set(purchase,key('arrival'));await loadPurchases();await showPurchase(purchase);
  });
  $('purchase-close').addEventListener('click',event=>perform('采购单已关闭，未到货需求已恢复',async()=>{await api('POST','/api/staff/purchases/'+purchase+'/close');await loadPurchases();await showPurchase(purchase);},event.currentTarget));
  for(const name of ['stock','shortages','purchases']) $(name+'-refresh').addEventListener('click',event=>perform('页面已更新',loaders[name],event.currentTarget));
  addLine($('manual-receipt-lines'));renderSelection();
  return {loaders,reset(){
    metadata=null;editing=purchase=shortage=null;selected.clear();arrivalKeys.clear();clearBook();resetShortage();
    for(const id of ['staff-book-list','receipt-list','movement-list','receipt-items','shortage-list','purchase-list','arrival-lines']) $(id).replaceChildren();
    $('receipt-details').hidden=$('purchase-details').hidden=true;$('manual-receipt-lines').replaceChildren();addLine($('manual-receipt-lines'));renderSelection();
    for(const k of Object.keys(requests)) requests[k]=key(k);
  }};
}

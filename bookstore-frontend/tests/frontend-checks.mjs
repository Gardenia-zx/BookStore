import assert from 'node:assert/strict';
import {readFileSync, existsSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {resolve,dirname} from 'node:path';
import vm from 'node:vm';

const root=resolve(dirname(fileURLToPath(import.meta.url)),'..');
const staticDir=resolve(root,'src');
const js=readFileSync(resolve(staticDir,'app.js'),'utf8');
const apiSource=readFileSync(resolve(staticDir,'api.js'),'utf8');
const categories=JSON.parse(readFileSync(resolve(staticDir,'categories.json'),'utf8'));
assert.equal(categories.length,16);
assert.equal(new Set(categories.map(category=>category.name)).size,16);
const html=readFileSync(resolve(staticDir,'index.html'),'utf8');
assert.doesNotMatch(html.replace(/<[^>]*>/g,' '),/[A-Za-z]/,'Static interface text must be Chinese');
assert.doesNotMatch(html,/banner-\d-(?:desktop|mobile)\.png/,'English artwork must not appear in the carousel');
const ids=[...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]);
assert.equal(new Set(ids).size,ids.length,'Duplicate HTML ids');
const missing=[...js.matchAll(/\$\("([^"\n]+)"\)/g)].map(m=>m[1]).filter(id=>!ids.includes(id));
assert.deepEqual([...new Set(missing)],[],'JS refers to missing HTML elements');
const operations=readFileSync(resolve(staticDir,'operations.js'),'utf8');
const operationIds=[...operations.matchAll(/\$\('([^'\n]+)'\)/g)].map(m=>m[1]);
assert.deepEqual([...new Set(operationIds.filter(id=>!ids.includes(id)))],[],'Operations module refers to missing HTML elements');

for(const m of html.matchAll(/(?:src|href)="(\/assets\/[^"?#]+)"/g))assert.ok(existsSync(resolve(root,'public',m[1].slice(1))),m[1]);

function source(start,end){return js.slice(js.indexOf(start),js.indexOf(end,js.indexOf(start)));}
const context=vm.createContext({state:{cart:new Map()},showMessage:()=>{},renderCart:()=>{},openDialog:()=>{},animateCart:()=>{},URLSearchParams,AbortSignal,__API_BASE_URL__:'https://api.example.com'});
vm.runInContext(apiSource.replaceAll('export async function','async function'),context);
context.response={ok:false,status:401,text:async()=>JSON.stringify({message:'Unauthorized'})};
await assert.rejects(vm.runInContext('readResponse(response,"/api/auth/login")',context),/账号或密码不正确/);
context.response={ok:false,status:409,text:async()=>JSON.stringify({detail:'账户余额不足'})};
await assert.rejects(vm.runInContext('readResponse(response,"/api/staff/orders/1/shipments")',context),/账户余额不足/);
const requests=[];
context.fetch=async (url,options)=>{
  requests.push({url,...options});
  return {ok:true,text:async()=>url.endsWith('/csrf')?JSON.stringify({headerName:'X-CSRF-TOKEN',token:'test-token'}):''};
};
await vm.runInContext('api("POST","/api/auth/login",{username:"reader",password:"test-password"},true)',context);
assert.deepEqual(requests.map(r=>r.url),['https://api.example.com/api/auth/csrf','https://api.example.com/api/auth/login']);
assert.ok(requests.every(r=>r.credentials==='include'),'Independent origins must retain the session cookie');
assert.equal(requests[1].headers['X-CSRF-TOKEN'],'test-token');
assert.equal(requests[1].body,'username=reader&password=test-password');
vm.runInContext(source('function priceMinor(','function quantityInput('),context);
assert.equal(vm.runInContext('priceMinor("0.10") + priceMinor("0.20")',context),30n);
assert.equal(vm.runInContext('priceMinor("99999999.99")',context),9999999999n);
assert.throws(()=>vm.runInContext('priceMinor("-1.00")',context));
assert.throws(()=>vm.runInContext('priceMinor("1.001")',context));
context.state.cart.set('A',{price:'59.80',quantity:3});
assert.equal(vm.runInContext('cartAmount(15)',context),15249n,'Discount is rounded per unit before multiplying quantity');
context.state.cart.clear();context.state.cart.set('A',{price:'99999999.99',quantity:1000000});
assert.equal(vm.runInContext('cartAmount()',context),9999999999000000n,'Large totals must not lose integer precision');
vm.runInContext(source('function addToCart(','function renderBookGrid('),context);
context.state.cart.clear();context.state.user=null;
context.row={book_no:'9787040591255',title:'数据库系统概论',price:'59.00',stock_qty:0};
vm.runInContext('addToCart(row,2)',context);
assert.equal(context.state.cart.get(context.row.book_no).quantity,2,'Out-of-stock books remain orderable');
vm.runInContext('addToCart(row,0)',context);assert.equal(context.state.cart.get(context.row.book_no).quantity,2);
vm.runInContext('addToCart(row,1000000)',context);assert.equal(context.state.cart.get(context.row.book_no).quantity,2);
context.state.user={role:'STAFF'};vm.runInContext('addToCart(row,1)',context);
assert.equal(context.state.cart.get(context.row.book_no).quantity,2,'Staff cannot place customer orders');
const categoryRequests=[];let diverseShelf;
context.categories=categories;
context.$=id=>id;
context.api=async(method,path)=>{
  const params=new URL('https://local.example'+path).searchParams;
  categoryRequests.push(params);
  return [{book_no:params.get('keyword'),title:'图书'}];
};
context.renderBookGrid=(target,rows)=>{diverseShelf={target,rows};};
context.code=encodeURIComponent;
vm.runInContext(source('function categoryQuery(','function renderCategoryLinks(')+source('async function loadDiverseShelf(','async function loadHome('),context);
await vm.runInContext('loadDiverseShelf()',context);
assert.equal(diverseShelf.target,'home-books');
assert.equal(diverseShelf.rows.length,16,'Featured shelf must represent every category');
assert.equal(new Set(diverseShelf.rows.map(book=>book.category_name)).size,16);
assert.ok(categoryRequests.every(params=>params.get('fuzzy')==='false'&&params.get('size')==='1'),'Category navigation uses exact tags through the existing API');
context.closeSearch=()=>{};context.location={hash:''};
vm.runInContext(source('function submitQuick(','function statusBadge('),context);
for(const query of ['数据库','鲁迅','文学小说','978-7-000-00000-1']) {
  context.searchData={query:'  '+query+'  '};
  vm.runInContext('submitQuick(searchData)',context);
  const params=new URLSearchParams(context.location.hash.split('?')[1]);
  assert.deepEqual([...params.entries()],[['q',query]],'Search submits a single trimmed query for backend matching');
}
assert.throws(()=>vm.runInContext('submitQuick({query:"   "})',context),/请输入搜索内容/);
console.log('PASS Chinese interface, HTML references, local assets, cross-origin session + CSRF, exact money arithmetic, cart limits, role guard, diverse category shelf and unified search submission');

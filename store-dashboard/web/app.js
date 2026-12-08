// Store dashboard: the shop owner's work tool on a PC.
// Talks to the shop's server (/v1/owner/...). Name, colours and currency come
// from the server's /v1/config, so the same files serve every shop (white label).
(() => {
  'use strict';

  // ------------------------------------------------------------- basics
  const store = {
    get(key) { try { return localStorage.getItem(key); } catch { return null; } },
    set(key, value) { try { if (value == null) localStorage.removeItem(key); else localStorage.setItem(key, value); } catch { /* private mode */ } },
  };
  // The server is normally the same address the dashboard was opened from.
  const API = (new URLSearchParams(location.search).get('api') || store.get('api') || '').replace(/\/+$/, '');
  const ICONS = window.ICONS || {};
  const $ = (selector, root = document) => root.querySelector(selector);
  const esc = (value) => String(value ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const ic = (name, size = 20, sw = 2) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" style="flex:none">${ICONS[name] || ''}</svg>`;
  const initials = (name) => String(name || '?').split(/\s+/).map((w) => w[0] || '').join('').slice(0, 2).toUpperCase();

  const STATUS = { new: 'New', packing: 'Packing', ready: 'Ready to go', onway: 'On the way', arrived: 'At the door', delivered: 'Delivered', returned: 'Returned', cancelled: 'Cancelled' };
  const OPEN = ['new', 'packing', 'ready', 'onway', 'arrived'];
  const PAYMENT = {
    test: ['Test order', 'off'], pending: ['Waiting for payment', 'low'], authorized: ['Reserved on card', 'good'], paid: ['Paid', 'good'],
    partially_refunded: ['Partly refunded', 'low'], refunded: ['Refunded', 'off'], released: ['Reservation released', 'off'], failed: ['Payment failed', 'bad'],
  };
  const ROLES = { rider: 'Rider', packer: 'Packer', both: 'Rider and packer' };
  const AUDIT = {
    login: 'Logged in', store_changed: 'Store settings changed', refund: 'Refund', rider_assigned: 'Rider assigned', order_cancelled: 'Order cancelled',
    category_added: 'Category added', product_added: 'Product added', product_changed: 'Product changed', staff_added: 'Team member added',
    staff_changed: 'Team member changed', staff_password_reset: 'Password reset', two_step_on: 'Two-step login on', two_step_off: 'Two-step login off',
    privacy_cleanup: 'Old personal data deleted', privacy_run: 'Personal data deleted by hand', account_deleted: 'Customer deleted account',
    product_picture: 'Product picture uploaded', product_picture_removed: 'Product picture removed', products_imported: 'Products imported from Excel',
    invoices_exported: 'Invoices downloaded',
  };
  const PAGES = [
    ['overview', 'shop', 'Overview'], ['orders', 'box', 'Orders'], ['map', 'map', 'Live map'], ['products', 'basket', 'Products'],
    ['team', 'user', 'Team'], ['kpis', 'chart', 'Figures'], ['invoices', 'receipt', 'Invoices'], ['settings', 'settings', 'Settings'],
  ];

  const S = {
    config: null, token: store.get('owner-token'), owner: JSON.parse(store.get('owner') || 'null'),
    page: (location.hash || '#overview').slice(1), orders: [], doneOrders: [], staff: [], products: [], categories: [], kpis: null,
    range: 'today', ofilter: 'open', oq: '', pq: '', pcat: 'all', seen: null, maps: [], timer: null, drawerMap: null,
    invoices: [], invFrom: '', invTo: '', invoiceById: new Map(), importPlan: null,
  };
  if (!PAGES.some(([id]) => id === S.page)) S.page = 'overview';

  // ------------------------------------------------------------- server
  class ApiError extends Error {
    constructor(status, code, message, data) { super(message); this.status = status; this.code = code; this.data = data; }
  }
  async function api(method, path, body) {
    const headers = { 'content-type': 'application/json' };
    if (S.token) headers.authorization = `Bearer ${S.token}`;
    let response;
    try {
      response = await fetch(API + path, { method, headers, body: body ? JSON.stringify(body) : undefined });
    } catch {
      throw new ApiError(0, 'offline', 'The server cannot be reached. Is it running?');
    }
    const data = await response.json().catch(() => null);
    if (!response.ok) {
      if (response.status === 401 && S.token && !path.endsWith('/login')) logout('Please log in again.');
      throw new ApiError(response.status, data?.error?.code || 'error', data?.error?.message || `The server answered ${response.status}.`, data);
    }
    return data;
  }

  // ------------------------------------------------------------- shop formats
  const decimals = () => S.config?.currency?.decimals ?? 2;
  const money = (amount) => `${S.config?.currency?.code || 'AED'} ${((amount || 0) / 10 ** decimals()).toFixed(decimals())}`;
  const toMinor = (text) => Math.round(Number(String(text).replace(',', '.')) * 10 ** decimals());
  const toMajor = (amount) => ((amount || 0) / 10 ** decimals()).toFixed(decimals());
  const shopTime = (iso) => new Date(Date.parse(iso) + (S.config?.utcOffsetHours ?? 4) * 3_600_000);
  /** Pictures uploaded to the shop's server have addresses starting with /v1/images/. */
  const imgSrc = (url) => (!url ? '' : url.startsWith('/') ? API + url : url);
  const qty = (n) => String(Math.round(Number(n) * 1000) / 1000);
  function download(blob, name) {
    const link = document.createElement('a');
    link.href = URL.createObjectURL(blob);
    link.download = name;
    document.body.append(link);
    link.click();
    setTimeout(() => { URL.revokeObjectURL(link.href); link.remove(); }, 1000);
  }
  function clock(iso) {
    if (!iso) return '';
    const d = shopTime(iso);
    const h = d.getUTCHours();
    return `${((h + 11) % 12) + 1}:${String(d.getUTCMinutes()).padStart(2, '0')} ${h < 12 ? 'am' : 'pm'}`;
  }
  function when(iso) {
    if (!iso) return '';
    const d = shopTime(iso);
    const today = shopTime(new Date().toISOString());
    const sameDay = d.toISOString().slice(0, 10) === today.toISOString().slice(0, 10);
    return sameDay ? clock(iso) : `${d.getUTCDate()} ${'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split(' ')[d.getUTCMonth()]}, ${clock(iso)}`;
  }
  const ago = (iso) => {
    if (!iso) return '';
    const min = Math.round((Date.now() - Date.parse(iso)) / 60000);
    return min < 1 ? 'just now' : min < 60 ? `${min} min ago` : when(iso);
  };

  function applyBrand(brand) {
    if (!brand) return;
    const root = document.documentElement.style;
    root.setProperty('--brand', brand.primary);
    root.setProperty('--series', brand.primary);
    root.setProperty('--soft', brand.primarySoft);
    root.setProperty('--lime', brand.accent);
    root.setProperty('--mint', brand.mint);
    root.setProperty('--bg', brand.background);
    root.setProperty('--hero', `linear-gradient(170deg, ${brand.heroStart} 0%, ${brand.heroEnd} 100%)`);
  }

  // ------------------------------------------------------------- small pieces
  const chip = (status) => `<span class="st ${esc(status)}">${esc(STATUS[status] || status)}</span>`;
  const payChip = (order) => { const [label, tone] = PAYMENT[order.paymentStatus] || [order.paymentStatus, 'off']; return `<span class="st ${tone}">${esc(label)}</span>`; };
  const sw = (action, on, label, value = '') => `<button class="sw" role="switch" aria-checked="${on}" aria-label="${esc(label)}" data-a="${action}" data-v="${esc(value)}"></button>`;
  const riderName = (id) => S.staff.find((s) => s.id === id)?.name;
  const levelChip = (p) => ({ ok: '<span class="st good">In stock</span>', low: `<span class="st low">${ic('alert', 14, 2.4)} Low</span>`, out: `<span class="st bad">${ic('x', 14, 2.8)} Out</span>` }[p.level]);
  const staffChip = (s) => (!s.active ? '<span class="st off">Deactivated</span>' : s.activeOrders ? '<span class="st onway">On delivery</span>' : s.online ? '<span class="st good">Online</span>' : '<span class="st off">Offline</span>');

  const badge = () => (S.logo ? `<img src="${S.logo}" alt="" style="width:34px;height:34px;border-radius:10px;object-fit:contain;background:#fff">` : `<i>${esc(initials(S.config.shortName))}</i>`);

  function toast(message) {
    const box = $('#toast');
    box.innerHTML = `<span>${esc(message)}</span>`;
    clearTimeout(toast.timer);
    toast.timer = setTimeout(() => { box.innerHTML = ''; }, 3200);
  }
  function beep() {
    try {
      const ctx = new (window.AudioContext || window.webkitAudioContext)();
      [0, 0.18].forEach((start) => {
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.frequency.value = 880;
        gain.gain.setValueAtTime(0.0001, ctx.currentTime + start);
        gain.gain.exponentialRampToValueAtTime(0.2, ctx.currentTime + start + 0.02);
        gain.gain.exponentialRampToValueAtTime(0.0001, ctx.currentTime + start + 0.15);
        osc.connect(gain).connect(ctx.destination);
        osc.start(ctx.currentTime + start);
        osc.stop(ctx.currentTime + start + 0.16);
      });
    } catch { /* no sound */ }
  }
  const fail = (error) => toast(error?.message || 'Something went wrong.');

  // ------------------------------------------------------------- start
  async function boot() {
    try {
      S.config = (await api('GET', '/v1/config')).shop;
    } catch (error) {
      $('#app').innerHTML = `<div class="login"><div class="card pad" style="max-width:420px"><h1 class="d" style="font-size:24px">Server not reachable</h1><p class="sec" style="margin-top:8px">${esc(error.message)}</p><button class="btn" style="margin-top:16px" data-a="reload">Try again</button></div></div>`;
      return;
    }
    applyBrand(S.config.brand);
    // The shop's own logo, if one was set up (shops/<id>/assets/logo.png).
    try {
      const head = await fetch('shop/logo.png', { method: 'HEAD' });
      if (head.ok && (head.headers.get('content-type') || '').startsWith('image/')) S.logo = 'shop/logo.png';
    } catch { /* initials instead */ }
    document.title = `${S.config.name} · Store dashboard`;
    if (S.token) startApp();
    else renderLogin();
  }

  function renderLogin(mode = 'login', message = '', keep = {}) {
    stopTimer();
    const setup = mode === 'setup';
    const needCode = mode === 'code';
    $('#app').innerHTML = `<div class="login"><form data-form="${setup ? 'setup' : 'login'}" novalidate>
      <div class="row" style="gap:10px"><span class="brandlogo" style="padding:0">${badge()}</span><div><h1 class="d" style="font-size:22px">${esc(S.config.name)}</h1><div class="sec" style="font-size:14px">Store dashboard</div></div></div>
      ${setup ? `<p class="sec" style="margin-top:16px;font-size:14px">First start: create the owner login. You need the setup key of this server.</p>
        <label class="fl" for="f-key">Setup key</label><input class="fi" id="f-key" name="setupKey" autocomplete="off" required>
        <label class="fl" for="f-name">Your name</label><input class="fi" id="f-name" name="name" autocomplete="name">` : ''}
      <label class="fl" for="f-email">Email</label><input class="fi" id="f-email" name="email" type="email" autocomplete="username" required value="${esc(keep.email || '')}">
      <label class="fl" for="f-pass">Password${setup ? ' (at least 10 characters)' : ''}</label><input class="fi" id="f-pass" name="password" type="password" autocomplete="${setup ? 'new-password' : 'current-password'}" required value="${esc(keep.password || '')}">
      ${needCode ? '<label class="fl" for="f-code">Code from your authenticator app</label><input class="fi" id="f-code" name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" required>' : ''}
      ${message ? `<div class="${message.startsWith('✓') ? 'ok' : 'err'}" role="alert">${esc(message.replace(/^✓ /, ''))}</div>` : ''}
      <button class="btn" type="submit" style="width:100%;margin-top:18px">${setup ? 'Create login' : 'Log in'}</button>
      <button type="button" class="sec" data-a="loginMode" data-v="${setup ? 'login' : 'setup'}" style="display:block;margin:14px auto 0;font-size:14px;text-decoration:underline">${setup ? 'Back to login' : 'First start? Create the owner login'}</button>
    </form></div>`;
    ($('#f-code') || $('#f-email'))?.focus();
  }

  function logout(message) {
    if (S.token) api('POST', '/v1/owner/logout').catch(() => null);
    S.token = null;
    store.set('owner-token', null);
    closeDrawer();
    renderLogin('login', message || '');
  }

  async function startApp() {
    renderShell();
    await refresh(true);
    stopTimer();
    S.timer = setInterval(() => refresh(false), 6000);
  }
  const stopTimer = () => { clearInterval(S.timer); S.timer = null; };

  // ------------------------------------------------------------- data refresh
  async function refresh(first) {
    if (!S.token) return;
    try {
      const [orders, staff, store_] = await Promise.all([api('GET', '/v1/owner/orders?status=open'), api('GET', '/v1/owner/staff'), api('GET', '/v1/owner/store')]);
      S.orders = orders.orders;
      S.staff = staff.staff;
      S.config.open = store_.store.open;
      S.config.name = store_.store.name;
      S.config.delivery.fee = store_.store.deliveryFee;
      S.config.delivery.freeFrom = store_.store.freeDeliveryFrom;
      const fresh = S.orders.filter((o) => o.status === 'new' && S.seen && !S.seen.has(o.id));
      S.seen = new Set(S.orders.map((o) => o.id).concat(S.seen ? [...S.seen] : []));
      if (fresh.length && !first) {
        beep();
        toast(fresh.length === 1 ? `New order #${fresh[0].code}` : `${fresh.length} new orders`);
      }
      const waiting = S.orders.filter((o) => o.status === 'new').length;
      document.title = `${waiting ? `(${waiting}) ` : ''}${S.config.name} · Store dashboard`;
      if (first) await loadPage();
      else await updatePage();
      renderNav();
    } catch (error) {
      if (error.status !== 401 && first) fail(error);
    }
  }

  // ------------------------------------------------------------- shell
  function renderShell() {
    $('#app').innerHTML = `<div id="shell"><aside id="side"></aside><main><div class="top" id="top"></div><div class="content" id="view"></div></main></div>`;
    renderNav();
  }
  function renderNav() {
    const side = $('#side');
    if (!side) return;
    const count = { orders: S.orders.filter((o) => o.status === 'new').length, products: S.products.filter((p) => p.level !== 'ok' && p.visible).length };
    side.innerHTML = `<div class="brandlogo d">${badge()}<span>${esc(S.config.shortName)}</span></div>
      <nav aria-label="Pages">${PAGES.map(([id, icon, label]) => `<a href="#${id}" class="nav ${S.page === id ? 'on' : ''}" ${S.page === id ? 'aria-current="page"' : ''}>${ic(icon)}<span>${label}</span>${count[id] ? `<span class="cnt">${count[id]}</span>` : ''}</a>`).join('')}</nav>
      <div class="foot">${esc(S.owner?.email || '')}<br><button data-a="logout">Log out</button></div>`;
    const top = $('#top');
    const title = PAGES.find(([id]) => id === S.page)[2];
    top.innerHTML = `<h1 class="d" style="font-size:22px;flex:1">${title}</h1>
      <div class="row" style="gap:10px"><span class="sec" style="font-size:14px">${S.config.open ? 'Open for orders' : 'Closed'}</span>${sw('storeOpen', S.config.open, 'Store open for orders')}</div>`;
  }

  window.addEventListener('hashchange', () => {
    const page = location.hash.slice(1);
    if (!PAGES.some(([id]) => id === page) || page === S.page || !S.token) return;
    S.page = page;
    closeDrawer();
    renderNav();
    loadPage();
  });

  // ------------------------------------------------------------- pages
  function destroyMaps() {
    S.maps.forEach((m) => m.destroy());
    S.maps = [];
  }

  async function loadInvoices() {
    if (!S.invFrom) [S.invFrom, S.invTo] = monthRange();
    S.invoices = (await api('GET', `/v1/owner/invoices?from=${S.invFrom}&to=${S.invTo}`)).invoices;
    S.invoices.forEach((i) => S.invoiceById.set(i.id, i));
  }

  async function loadPage() {
    destroyMaps();
    const view = $('#view');
    if (!view) return;
    try {
      if (S.page === 'products' || S.page === 'overview') await loadProducts();
      if (S.page === 'orders' && S.ofilter !== 'open') await loadDone();
      if (S.page === 'kpis' || S.page === 'overview') S.kpis = await api('GET', `/v1/owner/kpis?range=${S.page === 'overview' ? 'today' : S.range}`);
      if (S.page === 'invoices') await loadInvoices();
      if (S.page === 'settings') {
        [S.security, S.privacy, S.audit] = await Promise.all([api('GET', '/v1/owner/security'), api('GET', '/v1/owner/privacy'), api('GET', '/v1/owner/audit')]);
      }
    } catch (error) {
      if (error.status !== 401) fail(error);
    }
    view.innerHTML = PAGE[S.page]();
    view.scrollTop = 0;
    if (S.page === 'overview') mountMap($('#mini-map'), 320);
    if (S.page === 'map') mountMap($('#big-map'), Math.max(420, window.innerHeight - 190));
  }

  // Called by the timer: change only what moves, so maps and inputs stay put.
  async function updatePage() {
    if (S.page === 'overview') {
      const part = $('#live');
      if (part) part.innerHTML = liveOrders();
      const att = $('#attention');
      if (att) att.innerHTML = attention();
    } else if (S.page === 'orders' && S.ofilter === 'open') {
      const part = $('#order-table');
      if (part) part.innerHTML = orderTable(filteredOrders());
    } else if (S.page === 'team') {
      const part = $('#team-table');
      if (part) part.innerHTML = teamTable();
    } else if (S.page === 'map') {
      const part = $('#map-list');
      if (part) part.innerHTML = mapList();
    }
    S.maps.forEach((m) => m.show(mapPoints()));
  }

  async function loadProducts() {
    const [products, categories] = await Promise.all([api('GET', '/v1/owner/products'), api('GET', '/v1/owner/categories')]);
    S.products = products.products;
    S.categories = categories.categories;
  }
  async function loadDone() {
    const since = new Date(Date.now() - 30 * 86_400_000).toISOString();
    S.doneOrders = (await api('GET', `/v1/owner/orders?status=done&since=${encodeURIComponent(since)}`)).orders;
  }

  function mapPoints() {
    const pts = [{ id: 'store', kind: 'store', lat: S.config.store.location.lat, lng: S.config.store.location.lng, title: S.config.name }];
    S.orders.filter((o) => o.location).forEach((o) => pts.push({ id: `o${o.id}`, kind: 'order', label: String(o.code).split('-').pop().slice(-3), lat: o.location.lat, lng: o.location.lng, title: `#${o.code} · ${o.customer.name} · ${STATUS[o.status]}`, onClick: () => openOrder(o.id) }));
    S.staff.filter((s) => s.active && s.location && s.online).forEach((s) => pts.push({ id: `s${s.id}`, kind: s.activeOrders ? 'rider' : 'free', label: initials(s.name), lat: s.location.lat, lng: s.location.lng, title: `${s.name} · ${s.activeOrders ? 'on delivery' : 'free'} · ${ago(s.location.at)}`, onClick: () => openStaff(s.id) }));
    return pts;
  }
  async function mountMap(element, height) {
    if (!element) return;
    element.style.height = `${height}px`;
    const map = await ShopMap.create(element, { center: S.config.store.location, key: S.config.maps.browserKey, zoom: 13 });
    if (!element.isConnected) { map.destroy(); return; }
    S.maps.push(map);
    if (S.config.delivery.radiusKm) map.circle(S.config.store.location, S.config.delivery.radiusKm);
    map.show(mapPoints());
    map.fit();
  }

  // ---- overview
  function attention() {
    const out = [];
    S.orders.filter((o) => o.status === 'new' && !o.staffId).forEach((o) => out.push(`<div class="note">${ic('alert', 18, 2.2)}<span>#${esc(o.code)} · ${esc(o.customer.name || 'Deleted (privacy)')} · waiting for a rider since ${clock(o.times.created)}</span><button data-a="order" data-v="${o.id}">Assign a rider</button></div>`));
    S.orders.filter((o) => o.problem && OPEN.includes(o.status)).forEach((o) => out.push(`<div class="note bad">${ic('alert', 18, 2.2)}<span>#${esc(o.code)} · ${esc(o.problem)}</span><button data-a="order" data-v="${o.id}">Open</button></div>`));
    const out0 = S.products.filter((p) => p.visible && p.level === 'out').length;
    if (out0) out.push(`<div class="note">${ic('basket', 18, 2.2)}<span>${out0} ${out0 === 1 ? 'product is' : 'products are'} out of stock. Customers see them as sold out.</span><button data-a="go" data-v="products">Open products</button></div>`);
    if (!S.config.open) out.push(`<div class="note bad">${ic('alert', 18, 2.2)}<span>The store is closed. Customers cannot place orders.</span><button data-a="storeOpen">Open now</button></div>`);
    return out.join('');
  }
  const liveOrders = () => (S.orders.length ? `<div class="tw"><table class="tbl"><thead><tr><th>Order</th><th class="num">Placed</th><th>Customer</th><th class="num">Total</th><th>Status</th><th>Rider</th></tr></thead><tbody>${S.orders.map((o) => `<tr data-a="order" data-v="${o.id}" tabindex="0"><td><b>#${esc(o.code)}</b></td><td class="num">${clock(o.times.created)}</td><td>${esc(o.customer.name || 'Deleted (privacy)')}</td><td class="num">${money(o.total)}</td><td>${chip(o.status)}</td><td>${o.staffId ? esc(riderName(o.staffId) || '–') : '<span style="color:var(--bad);font-weight:600">None yet</span>'}</td></tr>`).join('')}</tbody></table></div>` : '<div class="empty">No open orders right now.</div>');
  const tile = (label, value, note = '') => `<div class="card pad tile"><div class="sec" style="font-size:14px">${label}</div><b>${value}</b>${note ? `<div class="vs">${note}</div>` : ''}</div>`;

  const PAGE = {};
  PAGE.overview = () => {
    const k = S.kpis || {};
    const riders = S.staff.filter((s) => s.active && s.online && s.role !== 'packer');
    return `<div class="g" style="gap:12px;margin-bottom:16px" id="attention">${attention()}</div>
      <div class="g" style="grid-template-columns:repeat(4,minmax(0,1fr));margin-bottom:16px">
        ${tile('Orders today', k.orders ?? 0, `${k.delivered ?? 0} delivered`)}
        ${tile('Revenue today', money(k.revenue || 0), k.refunded ? `${money(k.refunded)} refunded` : 'delivered orders')}
        ${tile('Delivery time', k.averageDeliveryMinutes == null ? '–' : `${k.averageDeliveryMinutes} min`, 'average, order to door')}
        ${tile('Riders online', riders.length, `${riders.filter((r) => r.activeOrders).length} on delivery`)}
      </div>
      <div class="g" style="grid-template-columns:minmax(0,3fr) minmax(0,2fr)">
        <div class="card pad"><div class="row" style="justify-content:space-between;margin-bottom:8px"><h2 class="h2">Open orders</h2><a class="btn ghost sm" href="#orders">All orders</a></div><div id="live">${liveOrders()}</div></div>
        <div class="card pad"><div class="row" style="justify-content:space-between;margin-bottom:10px"><h2 class="h2">Riders and orders</h2><a class="btn ghost sm" href="#map">Large map</a></div><div class="map" id="mini-map"></div>
          <div class="legend"><span><i style="background:var(--ink)"></i>Store</span><span><i style="background:#E8590C"></i>Order</span><span><i style="background:var(--brand)"></i>Rider on delivery</span><span><i style="background:#fff;border:2px solid var(--brand);box-sizing:border-box"></i>Rider free</span></div></div>
      </div>`;
  };

  // ---- orders
  const filteredOrders = () => {
    const list = S.ofilter === 'open' ? S.orders : S.ofilter === 'done' ? S.doneOrders : [...S.orders, ...S.doneOrders].sort((a, b) => (a.times.created < b.times.created ? 1 : -1));
    const q = S.oq.trim().toLowerCase();
    return q ? list.filter((o) => `${o.code} ${o.customer.name} ${o.customer.phone} ${o.area} ${o.address}`.toLowerCase().includes(q)) : list;
  };
  const orderTable = (list) => (list.length ? `<table class="tbl"><thead><tr><th>Order</th><th class="num">Placed</th><th>Customer</th><th>Area</th><th>Delivery</th><th class="num">Total</th><th>Payment</th><th>Status</th><th>Rider</th></tr></thead><tbody>${list.map((o) => `<tr data-a="order" data-v="${o.id}" tabindex="0"><td><b>#${esc(o.code)}</b></td><td class="num">${when(o.times.created)}</td><td>${esc(o.customer.name || 'Deleted (privacy)')}</td><td>${esc(o.area || '–')}</td><td>${o.slot ? `${clock(o.slot.start)}–${clock(o.slot.end)}` : 'Now'}</td><td class="num">${money(o.total)}</td><td>${payChip(o)}</td><td>${chip(o.status)}</td><td>${o.staffId ? esc(riderName(o.staffId) || '–') : OPEN.includes(o.status) ? '<span style="color:var(--bad);font-weight:600">No rider yet</span>' : '–'}</td></tr>`).join('')}</tbody></table>` : '<div class="empty">No orders here.</div>');
  PAGE.orders = () => `<div class="row" style="flex-wrap:wrap;margin-bottom:14px">
      <div class="seg" role="group" aria-label="Which orders">${[['open', 'Open'], ['done', 'Finished (30 days)'], ['all', 'All']].map(([v, l]) => `<button class="${S.ofilter === v ? 'on' : ''}" data-a="ofilter" data-v="${v}" aria-pressed="${S.ofilter === v}">${l}</button>`).join('')}</div>
      <input class="fi" style="width:280px;margin-left:auto" type="search" placeholder="Search order, name, phone, area" aria-label="Search orders" data-input="oq" value="${esc(S.oq)}">
    </div><div class="card tw" id="order-table">${orderTable(filteredOrders())}</div>`;

  // ---- live map
  const mapList = () => {
    const riders = S.staff.filter((s) => s.active && s.role !== 'packer');
    return `<h2 class="h2" style="margin-bottom:8px">Riders</h2>${riders.length ? riders.map((s) => `<button class="row" style="width:100%;padding:8px 0;border-bottom:1px solid var(--sep)" data-a="staff" data-v="${s.id}"><span class="av">${esc(initials(s.name))}</span><span style="flex:1"><b>${esc(s.name)}</b><br><span class="sec" style="font-size:13px">${s.location ? `seen ${ago(s.location.at)}` : s.online ? 'no position shared' : 'offline'}</span></span>${staffChip(s)}</button>`).join('') : '<p class="sec">No riders yet. Add them under Team.</p>'}
      <h2 class="h2" style="margin:18px 0 8px">Orders on the map</h2>${S.orders.filter((o) => o.location).map((o) => `<button class="row" style="width:100%;padding:8px 0;border-bottom:1px solid var(--sep)" data-a="order" data-v="${o.id}"><b style="flex:1">#${esc(o.code)}</b><span class="sec" style="font-size:13px">${esc(o.area || '')}</span>${chip(o.status)}</button>`).join('') || '<p class="sec">No open orders with a map position.</p>'}`;
  };
  PAGE.map = () => `<div class="g" style="grid-template-columns:minmax(0,1fr) 320px">
      <div class="card pad"><div class="map" id="big-map"></div><div class="legend"><span><i style="background:var(--ink)"></i>Store</span><span><i style="background:#E8590C"></i>Order</span><span><i style="background:var(--brand)"></i>Rider on delivery</span><span><i style="background:#fff;border:2px solid var(--brand);box-sizing:border-box"></i>Rider free</span>${S.config.delivery.radiusKm ? `<span>Circle: delivery area, ${S.config.delivery.radiusKm} km</span>` : ''}</div></div>
      <div class="card pad" id="map-list" style="align-self:start">${mapList()}</div></div>`;

  // ---- products
  const catName = (id) => S.categories.find((c) => c.id === id)?.name || id;
  const filteredProducts = () => {
    const q = S.pq.trim().toLowerCase();
    return S.products.filter((p) => (S.pcat === 'all' || (S.pcat === 'attention' ? p.level !== 'ok' : p.categoryId === S.pcat)) && (!q || `${p.name} ${p.id}`.toLowerCase().includes(q)));
  };
  const productTable = () => {
    const list = filteredProducts();
    return list.length ? `<table class="tbl"><thead><tr><th></th><th>Product</th><th>Category</th><th>Unit</th><th class="num">Price</th><th class="num">Stock</th><th>Level</th><th>Visible</th><th></th></tr></thead><tbody>${list.map((p) => `<tr><td style="width:44px">${p.imageUrl ? `<img class="thumb" src="${esc(imgSrc(p.imageUrl))}" alt="" loading="lazy">` : `<span class="thumb none">${ic('image', 18)}</span>`}</td><td><b>${esc(p.name)}</b><br><span class="sec" style="font-size:12px">${esc(p.id)}</span></td><td>${esc(catName(p.categoryId))}</td><td>${esc(p.unit)}</td><td class="num">${money(p.price)}${p.oldPrice ? `<br><s class="sec" style="font-size:12px">${money(p.oldPrice)}</s>` : ''}</td>
      <td class="num"><input class="cell-in" type="number" min="0" step="1" value="${p.stock}" aria-label="Stock of ${esc(p.name)}" data-stock="${esc(p.id)}"></td><td>${levelChip(p)}</td><td>${sw('visible', p.visible, `Show ${p.name} to customers`, p.id)}</td><td><button class="btn ghost sm" data-a="product" data-v="${esc(p.id)}">Edit</button></td></tr>`).join('')}</tbody></table>` : '<div class="empty">No products found.</div>';
  };
  PAGE.products = () => `<div class="row" style="flex-wrap:wrap;margin-bottom:14px">
      <select class="fi" aria-label="Category" data-input="pcat"><option value="all">All categories</option><option value="attention" ${S.pcat === 'attention' ? 'selected' : ''}>Low or out of stock</option>${S.categories.map((c) => `<option value="${esc(c.id)}" ${S.pcat === c.id ? 'selected' : ''}>${esc(c.name)}</option>`).join('')}</select>
      <input class="fi" style="width:240px" type="search" placeholder="Search products" aria-label="Search products" data-input="pq" value="${esc(S.pq)}">
      <span style="flex:1"></span><button class="btn ghost" data-a="exportProducts">${ic('download', 18)} Excel</button><button class="btn ghost" data-a="importProducts">${ic('upload', 18)} Import from Excel</button>
      <button class="btn ghost" data-a="category">${ic('plus', 18)} Category</button><button class="btn" data-a="product" data-v="">${ic('plus', 18)} Product</button>
    </div><div class="card tw" id="product-table">${productTable()}</div>`;

  // ---- team
  const teamTable = () => (S.staff.length ? `<table class="tbl"><thead><tr><th>Name</th><th>Staff ID</th><th>Role</th><th>Phone</th><th>Status</th><th class="num">Open orders</th><th>Last position</th></tr></thead><tbody>${S.staff.map((s) => `<tr data-a="staff" data-v="${s.id}" tabindex="0"><td><div class="row" style="gap:10px"><span class="av">${esc(initials(s.name))}</span><b>${esc(s.name)}</b></div></td><td>${esc(s.staffId)}</td><td>${ROLES[s.role] || esc(s.role)}</td><td>${esc(s.phone || '–')}</td><td>${staffChip(s)}</td><td class="num">${s.activeOrders || 0}</td><td>${s.location ? ago(s.location.at) : '–'}</td></tr>`).join('')}</tbody></table>` : '<div class="empty">No team accounts yet. Add your first rider.</div>');
  PAGE.team = () => `<div class="row" style="margin-bottom:14px"><p class="sec" style="flex:1">Riders and packers log in to the team app with their Staff ID and the password shown once when you create the account.</p><button class="btn" data-a="newStaff">${ic('plus', 18)} Team member</button></div><div class="card tw" id="team-table">${teamTable()}</div>`;

  // ---- invoices
  function monthRange() {
    const today = shopTime(new Date().toISOString()).toISOString().slice(0, 10);
    return [`${today.slice(0, 8)}01`, today];
  }
  const invTable = () => (S.invoices.length ? `<table class="tbl"><thead><tr><th>Number</th><th>Type</th><th>Date</th><th>Order</th><th class="num">Net</th><th class="num">VAT</th><th class="num">Total</th></tr></thead><tbody>${S.invoices.map((i) => {
    const sign = i.kind === 'credit' ? -1 : 1;
    return `<tr data-a="invoice" data-v="${i.id}" tabindex="0"><td><b>${esc(i.number)}</b></td><td>${i.kind === 'credit' ? `<span class="st low">${esc(i.title)}</span>` : esc(i.title)}</td><td>${when(i.issuedAt)}</td><td>${esc(i.orderCode || '')}</td><td class="num">${money(sign * i.net)}</td><td class="num">${money(sign * i.vat)}</td><td class="num"><b>${money(sign * i.total)}</b></td></tr>`;
  }).join('')}</tbody></table>` : '<div class="empty">No invoices in this period. An invoice is made when an order is delivered.</div>');
  PAGE.invoices = () => {
    const sum = (key) => S.invoices.reduce((n, i) => n + (i.kind === 'credit' ? -1 : 1) * i[key], 0);
    return `<form data-form="invRange" class="row" style="flex-wrap:wrap;margin-bottom:14px">
      <label class="fl" style="margin:0" for="inv-from">From</label><input class="fi" id="inv-from" name="from" type="date" value="${esc(S.invFrom)}" required>
      <label class="fl" style="margin:0" for="inv-to">To</label><input class="fi" id="inv-to" name="to" type="date" value="${esc(S.invTo)}" required>
      <button class="btn ghost" type="submit">Show</button><span style="flex:1"></span>
      <button class="btn" type="button" data-a="exportInvoices">${ic('download', 18)} Download for the accountant (CSV)</button></form>
      ${S.config.invoice?.vatRegistered ? '' : `<div class="note" style="margin-bottom:12px">${ic('alert', 18)}<span>No VAT number (TRN) is set for this shop, so customers get receipts without VAT. Add the TRN in the shop settings file (invoice.trn).</span></div>`}
      <div class="g" style="grid-template-columns:repeat(3,minmax(0,1fr));margin-bottom:14px">
        <div class="card pad"><div class="sec">Sales without VAT</div><div class="d" style="font-size:24px">${money(sum('net'))}</div></div>
        <div class="card pad"><div class="sec">VAT</div><div class="d" style="font-size:24px">${money(sum('vat'))}</div></div>
        <div class="card pad"><div class="sec">Total (${S.invoices.length} ${S.invoices.length === 1 ? 'document' : 'documents'})</div><div class="d" style="font-size:24px">${money(sum('total'))}</div></div></div>
      <div class="card tw">${invTable()}</div>`;
  };

  // ---- figures
  function columns(values, labels, fmt) {
    const max = Math.max(1, ...values);
    const step = [1, 2, 5, 10, 20, 50, 100, 200, 500, 1000].find((s) => max / s <= 4) || 1000;
    const top = Math.ceil(max / step) * step;
    const ticks = [];
    for (let v = 0; v <= top; v += step) ticks.push(v);
    return `<div class="chart"><div class="yax">${ticks.slice().reverse().map((v) => `<span>${v}</span>`).join('')}</div>
      <div class="plot">${ticks.map((v) => `<i class="gl" style="bottom:${(v / top) * 100}%"></i>`).join('')}<div class="cols">${values.map((v, i) => `<div class="col" tabindex="0" title="${esc(labels[i])}: ${fmt(v)}"><span class="m" style="height:${(v / top) * 100}%">${v === max && v ? `<em>${fmt(v)}</em>` : ''}</span></div>`).join('')}</div></div>
      <div></div><div class="xax">${labels.map((l, i) => `<span>${i % 3 === 0 ? `<b>${esc(l)}</b>` : ''}</span>`).join('')}</div></div>`;
  }
  PAGE.kpis = () => {
    const k = S.kpis;
    if (!k) return '<div class="empty">No figures.</div>';
    const hours = Array.from({ length: 24 }, (_, h) => k.ordersByHour.find((r) => r.hour === h)?.orders || 0);
    const top = k.topProducts || [];
    const maxPieces = Math.max(1, ...top.map((t) => t.pieces));
    return `<div class="seg" role="group" aria-label="Period" style="margin-bottom:16px">${[['today', 'Today'], ['d7', 'Last 7 days'], ['d30', 'Last 30 days']].map(([v, l]) => `<button class="${S.range === v ? 'on' : ''}" data-a="range" data-v="${v}" aria-pressed="${S.range === v}">${l}</button>`).join('')}</div>
      <div class="g" style="grid-template-columns:repeat(4,minmax(0,1fr));margin-bottom:16px">
        ${tile('Orders', k.orders, `${k.cancelled} cancelled`)}${tile('Revenue', money(k.revenue), `${money(k.refunded)} refunded`)}
        ${tile('Average basket', money(k.averageBasket), 'per delivered order')}${tile('Delivery time', k.averageDeliveryMinutes == null ? '–' : `${k.averageDeliveryMinutes} min`, 'average, order to door')}
      </div>
      <div class="g" style="grid-template-columns:minmax(0,3fr) minmax(0,2fr)">
        <div class="card pad"><h2 class="h2">Orders by hour of day</h2>${columns(hours, hours.map((_, h) => `${((h + 11) % 12) + 1}${h < 12 ? 'am' : 'pm'}`), (v) => `${v} orders`)}</div>
        <div class="card pad"><h2 class="h2" style="margin-bottom:10px">Best sellers</h2>${top.length ? top.map((t) => `<div class="hb"><span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(t.name)}</span><span><i style="width:${Math.max(3, (t.pieces / maxPieces) * 100)}%"></i></span><b class="num">${t.pieces}</b></div>`).join('') : '<p class="sec">No sales in this period.</p>'}
          <h2 class="h2" style="margin:18px 0 8px">Stock</h2><p>${k.stock.out} out of stock · ${k.stock.low} running low <button class="btn ghost sm" style="margin-left:8px" data-a="stockAttention">Show</button></p></div>
      </div>`;
  };

  // ---- settings
  PAGE.settings = () => {
    const c = S.config;
    return `<div class="g" style="grid-template-columns:minmax(0,1fr) minmax(0,1fr)">
      <form class="card pad" data-form="store"><h2 class="h2">Store</h2>
        <label class="fl" for="s-name">Store name (shown in the apps)</label><input class="fi wide" id="s-name" name="name" value="${esc(c.name)}" maxlength="80" required>
        <div class="grid2"><div><label class="fl" for="s-fee">Delivery fee (${esc(c.currency.code)})</label><input class="fi wide" id="s-fee" name="fee" inputmode="decimal" value="${toMajor(c.delivery.fee)}"></div>
        <div><label class="fl" for="s-free">Free delivery from (${esc(c.currency.code)})</label><input class="fi wide" id="s-free" name="freeFrom" inputmode="decimal" value="${toMajor(c.delivery.freeFrom)}"></div></div>
        <div class="row" style="margin-top:16px"><span style="flex:1">Open for orders</span>${sw('storeOpen', c.open, 'Store open for orders')}</div>
        <button class="btn" style="margin-top:18px" type="submit">Save</button></form>
      <div class="card pad"><h2 class="h2">This shop</h2><p class="sec" style="font-size:14px;margin:6px 0 12px">Fixed for this shop. SDA changes these in the shop's settings file.</p>
        <dl class="dlist"><dt>Shop</dt><dd>${esc(c.id)}</dd><dt>Currency</dt><dd>${esc(c.currency.code)}</dd><dt>Address</dt><dd>${esc(c.store.address || '–')}</dd><dt>Phone</dt><dd>${esc(c.store.phone || '–')}</dd>
        <dt>Delivery area</dt><dd>${c.delivery.radiusKm ? `${c.delivery.radiusKm} km around the store` : 'no limit'}</dd><dt>Delivery promise</dt><dd>${c.delivery.minutes} minutes</dd>
        <dt>Payments</dt><dd>${c.payments === 'stripe' ? 'Stripe (card, Apple Pay, Google Pay)' : 'Off: orders are test orders'}</dd>
        <dt>Map</dt><dd>${c.maps.browserKey ? 'Google Maps' : 'OpenStreetMap (no Google key set)'}</dd><dt>Address search</dt><dd>${c.maps.search ? 'On (Google)' : 'Off (no server key)'}</dd></dl></div>
    </div>
    <div class="g" style="grid-template-columns:minmax(0,1fr) minmax(0,1fr);margin-top:16px">
      <div class="card pad"><h2 class="h2">Two-step login</h2>
        <p class="sec" style="font-size:14px;margin:6px 0 12px">After the password, a six-digit code from an authenticator app on your phone (Google Authenticator, Microsoft Authenticator, 1Password). Protects the dashboard if the password leaks.</p>
        ${S.security?.twoStep ? `<p><span class="st good">On</span></p><button class="btn ghost" style="margin-top:12px" data-a="twoStepOff">Switch off</button>` : `<p><span class="st bad">Off</span></p><button class="btn" style="margin-top:12px" data-a="twoStepOn">Switch on</button>`}</div>
      <div class="card pad"><h2 class="h2">Privacy</h2>
        <p class="sec" style="font-size:14px;margin:6px 0 12px">Name, phone, address, map position and chat of finished orders are deleted after <b>${S.privacy?.retentionWeeks ?? '–'} weeks</b>. Amounts and items stay for the bookkeeping. Customers keep their account and can delete it themselves in the app.</p>
        <dl class="dlist"><dt>Customer accounts</dt><dd>${S.privacy?.customerAccounts ?? '–'}</dd><dt>Orders with personal data</dt><dd>${S.privacy?.ordersWithPersonalData ?? '–'}</dd><dt>Orders made anonymous</dt><dd>${S.privacy?.ordersAnonymous ?? '–'}</dd></dl>
        <form data-form="privacyRun" class="row" style="margin-top:14px;flex-wrap:wrap"><span>Delete now for finished orders older than</span><input class="fi" style="width:70px" name="weeks" type="number" min="0" max="${S.privacy?.retentionWeeks ?? 8}" value="${S.privacy?.retentionWeeks ?? 8}" aria-label="Weeks"><span>weeks</span><button class="btn ghost sm" type="submit">Delete</button></form></div>
    </div>
    <div class="card pad" style="margin-top:16px"><h2 class="h2" style="margin-bottom:8px">Activity log</h2>
      ${S.audit?.entries?.length ? `<div class="tw"><table class="tbl"><thead><tr><th>When</th><th>Who</th><th>What</th><th>Order / item</th><th>Detail</th></tr></thead><tbody>${S.audit.entries.slice(0, 60).map((e) => `<tr><td>${when(e.at)}</td><td>${esc(e.actor === 'system' ? 'System' : e.actor.startsWith('owner') ? 'Owner' : e.actor)}</td><td>${esc(AUDIT[e.action] || e.action)}</td><td>${esc(e.target)}</td><td>${esc(e.detail)}</td></tr>`).join('')}</tbody></table></div>` : '<p class="sec">Nothing recorded yet.</p>'}</div>`;
  };

  // ------------------------------------------------------------- drawers
  function openDrawer(html) {
    S.drawerMap?.destroy();
    S.drawerMap = null;
    $('#drawer').innerHTML = `<div class="scrim" data-a="close"></div><div class="drawer" role="dialog" aria-modal="true">${html}</div>`;
    $('#drawer .drawer [autofocus]')?.focus();
  }
  function closeDrawer() {
    S.drawerMap?.destroy();
    S.drawerMap = null;
    const d = $('#drawer');
    if (d) d.innerHTML = '';
  }
  const head = (title, sub = '') => `<div class="row" style="align-items:flex-start;margin-bottom:16px"><div style="flex:1"><h2 class="d" style="font-size:22px">${title}</h2>${sub ? `<div class="sec" style="font-size:14px;margin-top:2px">${sub}</div>` : ''}</div><button class="x" data-a="close" aria-label="Close">${ic('x', 18)}</button></div>`;

  // ---- one order
  async function openOrder(id) {
    let data;
    try {
      data = await api('GET', `/v1/owner/orders/${id}`);
    } catch (error) { fail(error); return; }
    const o = data.order;
    const t = o.times;
    const steps = [['created', 'Ordered'], ['confirmed', 'Confirmed by the rider'], ['packed', 'Packed'], ['started', 'On the way'], ['arrived', 'At the door'], ['finished', o.status === 'cancelled' ? 'Cancelled' : o.status === 'returned' ? 'Brought back' : 'Delivered']];
    const riders = S.staff.filter((s) => s.active && s.role !== 'packer');
    const canAssign = ['new', 'packing', 'ready'].includes(o.status);
    const canCancel = ['new', 'packing', 'ready'].includes(o.status);
    const charged = (o.payment.charged || 0) - (o.payment.refunded || 0);
    const item = (i) => {
      const r = i.replacement;
      const short = i.packedQuantity != null && i.state === 'packed';
      const state = i.state === 'removed' ? '<span class="st bad">Not available</span>' : i.state === 'replaced' ? `<span class="st low">Replaced by ${esc(r.name)}</span>`
        : short ? `<span class="st low">Packed ${qty(i.packedQuantity)} of ${i.quantity}</span>` : i.state === 'packed' ? '<span class="st good">Packed</span>' : '';
      const billed = i.state === 'removed' ? 0 : i.state === 'replaced' ? Math.min(i.price, r.price) * i.quantity : Math.round(i.price * (short ? i.packedQuantity : i.quantity));
      return `<tr><td>${short ? qty(i.packedQuantity) : i.quantity} × ${esc(i.name)} <span class="sec">${esc(i.unit)}</span><br>${state}</td><td class="num">${i.state === 'removed' ? `<s class="sec">${money(i.price * i.quantity)}</s>` : money(billed)}</td></tr>`;
    };
    openDrawer(`${head(`#${esc(o.code)}`, `${chip(o.status)} ${payChip(o)}`)}
      ${o.privacyRemoved ? `<div class="note" style="margin-bottom:12px">${ic('lock', 18)}<span>Personal data of this order was deleted (privacy time limit or the customer deleted the account).</span></div>` : ''}
      ${o.problem ? `<div class="note bad" style="margin-bottom:12px">${ic('alert', 18)}<span>${esc(o.problem)}</span></div>` : ''}
      <div class="card pad" style="margin-bottom:12px"><dl class="dlist"><dt>Customer</dt><dd>${esc(o.customer.name || 'Deleted (privacy)')}</dd><dt>Phone</dt><dd><a href="tel:${esc(o.customer.phone)}" style="text-decoration:underline">${esc(o.customer.phone)}</a></dd>
        <dt>Address</dt><dd>${esc(o.address)}${o.area ? `, ${esc(o.area)}` : ''}</dd>${o.note ? `<dt>Note</dt><dd>${esc(o.note)}</dd>` : ''}<dt>Delivery</dt><dd>${o.slot ? `${when(o.slot.start)} – ${clock(o.slot.end)}` : 'As soon as possible'}</dd>
        ${o.handover ? `<dt>Handed over</dt><dd>${esc(o.handover)}</dd>` : ''}${o.feedback ? `<dt>Rider feedback</dt><dd>${esc(o.feedback)}</dd>` : ''}</dl>
        ${o.location ? `<div class="map" id="order-map" style="height:200px;margin-top:12px"></div><a class="btn ghost sm" style="margin-top:8px" target="_blank" rel="noopener" href="https://www.google.com/maps/dir/?api=1&destination=${o.location.lat},${o.location.lng}">${ic('arrow_ur', 16)} Open in Google Maps</a>` : '<p class="sec" style="font-size:13px;margin-top:8px">No map position for this address.</p>'}</div>
      <div class="card pad" style="margin-bottom:12px"><h3 class="h2" style="margin-bottom:6px">Rider</h3>
        ${canAssign ? `<div class="row"><select class="fi" style="flex:1" id="assign" aria-label="Rider"><option value="">${o.status === 'new' ? 'Any free rider may take it' : 'Choose a rider'}</option>${riders.map((s) => `<option value="${s.id}" ${o.staffId === s.id ? 'selected' : ''}>${esc(s.name)} · ${s.online ? (s.activeOrders ? 'on delivery' : 'free') : 'offline'}</option>`).join('')}</select><button class="btn" data-a="assign" data-v="${o.id}">Save</button></div>` : `<p>${esc(riderName(o.staffId) || '–')}</p>`}</div>
      <div class="card pad" style="margin-bottom:12px"><h3 class="h2">Items</h3><table class="tbl items"><tbody>${o.items.map(item).join('')}
        <tr><td class="sec">Delivery</td><td class="num">${o.deliveryFee ? money(o.deliveryFee) : 'Free'}</td></tr><tr><td><b>Total</b></td><td class="num"><b>${money(o.total)}</b></td></tr></tbody></table></div>
      <div class="card pad" style="margin-bottom:12px"><h3 class="h2" style="margin-bottom:8px">Progress</h3><ul class="tl">${steps.filter(([k]) => k !== 'finished' || t.finished).map(([k, label]) => `<li class="${t[k] ? '' : 'todo'}"><span>${label}</span><span class="sec">${t[k] ? clock(t[k]) : ''}</span></li>`).join('')}</ul></div>
      <div class="card pad" style="margin-bottom:12px"><h3 class="h2" style="margin-bottom:6px">Payment</h3><dl class="dlist"><dt>State</dt><dd>${payChip(o)}</dd>${o.payment.method ? `<dt>Method</dt><dd>${esc(o.payment.method)}</dd>` : ''}
        ${o.payment.authorized ? `<dt>Reserved</dt><dd>${money(o.payment.authorized)}</dd>` : ''}${o.payment.charged ? `<dt>Charged</dt><dd>${money(o.payment.charged)}</dd>` : ''}${o.payment.refunded ? `<dt>Refunded</dt><dd>${money(o.payment.refunded)}</dd>` : ''}</dl>
        ${data.refunds?.length ? `<ul style="margin:8px 0 0;padding-left:18px;font-size:14px">${data.refunds.map((r) => `<li>${money(r.amount)} · ${esc(r.reason)} · ${when(r.at)}</li>`).join('')}</ul>` : ''}
        ${charged > 0 ? `<form data-form="refund" data-v="${o.id}" class="row" style="margin-top:12px;flex-wrap:wrap"><input class="fi" style="width:110px" name="amount" inputmode="decimal" aria-label="Amount to refund" value="${toMajor(charged)}"><input class="fi" style="flex:1;min-width:140px" name="reason" placeholder="Reason" aria-label="Reason" required><button class="btn" type="submit">Refund</button></form>` : ''}
        ${S.config.payments === 'stripe' && o.paymentStatus !== 'test' ? `<button class="btn ghost sm" style="margin-top:10px" data-a="paySync" data-v="${o.id}">${ic('refresh', 16)} Ask Stripe again</button>` : ''}</div>
      ${(data.invoices || []).length ? `<div class="card pad" style="margin-bottom:12px"><h3 class="h2" style="margin-bottom:6px">Invoice</h3>${data.invoices.map((i) => { S.invoiceById.set(i.id, i); return `<div class="row" style="padding:6px 0"><span style="flex:1"><b>${esc(i.number)}</b> · ${esc(i.title)}</span><span>${money(i.total)}</span><button class="btn ghost sm" data-a="invoice" data-v="${i.id}">Show</button></div>`; }).join('')}</div>` : ''}
      ${data.messages?.length ? `<div class="card pad" style="margin-bottom:12px"><h3 class="h2" style="margin-bottom:6px">Chat with the customer</h3><div class="msgs">${data.messages.map((m) => `<div class="msg ${m.from === 'staff' ? 'me' : ''}">${esc(m.text)}<small>${m.from === 'customer' ? 'Customer' : m.from === 'staff' ? 'Rider' : m.from === 'system' ? 'System' : 'Store'} · ${clock(m.at)}</small></div>`).join('')}</div></div>` : ''}
      ${canCancel ? `<form data-form="cancel" data-v="${o.id}" class="card pad"><h3 class="h2">Cancel this order</h3><p class="sec" style="font-size:14px;margin:4px 0 8px">The goods go back into stock. A card reservation is released, a charged amount refunded.</p><input class="fi wide" name="reason" placeholder="Reason for the customer" aria-label="Reason"><button class="btn bad" style="margin-top:10px" type="submit">Cancel order</button></form>` : ''}`);
    if (o.location) {
      const element = $('#order-map');
      const map = await ShopMap.create(element, { center: o.location, key: S.config.maps.browserKey, zoom: 14 });
      if (!element.isConnected) { map.destroy(); return; }
      S.drawerMap = map;
      const rider = S.staff.find((s) => s.id === o.staffId && s.location);
      map.show([
        { kind: 'store', lat: S.config.store.location.lat, lng: S.config.store.location.lng, title: S.config.name },
        { kind: 'order', label: '', lat: o.location.lat, lng: o.location.lng, title: o.address },
        ...(rider ? [{ kind: 'rider', label: initials(rider.name), lat: rider.location.lat, lng: rider.location.lng, title: rider.name }] : []),
      ]);
      map.fit();
    }
  }

  // ---- two-step login
  async function openTwoStepOn() {
    let data;
    try { data = await api('POST', '/v1/owner/2fa/start'); } catch (error) { fail(error); return; }
    let qr = '';
    try {
      const code = window.qrcode(0, 'M');
      code.addData(data.uri);
      code.make();
      qr = code.createSvgTag(5, 8);
    } catch { /* the secret below still works */ }
    openDrawer(`${head('Switch on two-step login')}<form data-form="twoStepConfirm" class="card pad">
      <p>1. Open your authenticator app and scan this code.</p><div style="display:flex;justify-content:center;margin:12px 0">${qr}</div>
      <p class="sec" style="font-size:14px">Or type this key into the app:</p><div class="secret" style="font-size:15px;word-break:break-all">${esc(data.secret)}</div>
      <label class="fl" for="t-code">2. Enter the six-digit code the app shows</label><input class="fi wide" id="t-code" name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" required autofocus>
      <button class="btn" style="margin-top:18px" type="submit">Switch on</button></form>`);
  }
  function openTwoStepOff() {
    openDrawer(`${head('Switch off two-step login')}<form data-form="twoStepOff" class="card pad"><p class="sec" style="font-size:14px">Without it, the password alone opens the dashboard.</p>
      <label class="fl" for="o-pass">Password</label><input class="fi wide" id="o-pass" name="password" type="password" autocomplete="current-password" required autofocus>
      <label class="fl" for="o-code">Code from the app</label><input class="fi wide" id="o-code" name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" required>
      <button class="btn bad" style="margin-top:18px" type="submit">Switch off</button></form>`);
  }

  // ---- product form
  function pictureBox(p, isNew) {
    const preview = p.imageUrl ? `<img src="${esc(imgSrc(p.imageUrl))}" alt="">` : ic('image', 30, 1.6);
    if (isNew) return `<div class="pic-row"><div class="pic">${preview}</div><p class="sec" style="font-size:13px">Add the product first, then upload its picture here.</p></div>`;
    if (!S.config.features?.images) return `<div class="pic-row"><div class="pic">${preview}</div><p class="sec" style="font-size:13px">Uploading pictures needs the picture store (Cloudflare R2) of this shop. Until then use a picture address below.</p></div>`;
    return `<div class="pic-row"><div class="pic">${preview}</div><div><div class="row" style="gap:8px;flex-wrap:wrap"><label class="btn ghost sm" for="p-file" tabindex="0">${ic('upload', 16)} ${p.imageUrl ? 'Change picture' : 'Upload picture'}</label>
      <input id="p-file" type="file" accept="image/jpeg,image/png,image/webp,image/heic" data-file="picture" data-v="${esc(p.id)}" class="vh">
      ${p.imageUrl ? `<button class="btn ghost sm" type="button" data-a="removePicture" data-v="${esc(p.id)}">Remove</button>` : ''}</div>
      <p class="sec" style="font-size:13px;margin-top:6px">A photo from your phone or PC. It is made smaller automatically.</p></div></div>`;
  }

  /** Makes a photo at most 1000 px wide or high and stores it as WebP (JPEG where the browser cannot make WebP). */
  async function shrink(file) {
    const bitmap = await createImageBitmap(file);
    const scale = Math.min(1, 1000 / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.round(bitmap.height * scale);
    const g = canvas.getContext('2d');
    g.fillStyle = '#fff';
    g.fillRect(0, 0, canvas.width, canvas.height);
    g.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise((done) => canvas.toBlob(done, 'image/webp', 0.85));
    if (blob?.type === 'image/webp') return blob;
    return new Promise((done) => canvas.toBlob(done, 'image/jpeg', 0.85));
  }

  async function uploadPicture(id, file) {
    if (!file) return;
    if (file.size > 25 * 1024 * 1024) { toast('This file is too large.'); return; }
    let blob;
    try { blob = await shrink(file); } catch { toast('This file is not a picture the browser can open.'); return; }
    toast('Uploading …');
    try {
      const response = await fetch(`${API}/v1/owner/products/${encodeURIComponent(id)}/image`, { method: 'POST', headers: { authorization: `Bearer ${S.token}`, 'content-type': blob.type }, body: blob });
      const data = await response.json().catch(() => null);
      if (!response.ok) throw new ApiError(response.status, data?.error?.code, data?.error?.message || 'The picture could not be saved.');
      Object.assign(S.products.find((x) => x.id === id), data.product);
      toast('Picture saved.');
      openProduct(id);
      if (S.page === 'products') $('#product-table').innerHTML = productTable();
    } catch (error) { fail(error); }
  }

  function openProduct(id) {
    const p = S.products.find((x) => x.id === id) || { id: '', name: '', unit: '', price: 0, oldPrice: null, stock: 0, reorderLevel: 5, visible: true, imageUrl: '', categoryId: S.categories[0]?.id };
    const isNew = !id;
    openDrawer(`${head(isNew ? 'New product' : esc(p.name), isNew ? '' : esc(p.id))}<form data-form="product" data-v="${esc(id)}" class="card pad">
      <label class="fl" for="p-name">Name</label><input class="fi wide" id="p-name" name="name" value="${esc(p.name)}" maxlength="80" required autofocus>
      ${isNew ? `<label class="fl" for="p-id">Short code (letters, digits, hyphens)</label><input class="fi wide" id="p-id" name="id" maxlength="60" pattern="[a-z0-9-]+" placeholder="filled in from the name">` : ''}
      <label class="fl" for="p-cat">Category</label><select class="fi wide" id="p-cat" name="categoryId">${S.categories.map((c) => `<option value="${esc(c.id)}" ${c.id === p.categoryId ? 'selected' : ''}>${esc(c.name)}</option>`).join('')}</select>
      <div class="grid2"><div><label class="fl" for="p-unit">Unit</label><input class="fi wide" id="p-unit" name="unit" value="${esc(p.unit)}" placeholder="1 kg, 6 pieces" required></div>
      <div><label class="fl" for="p-price">Price (${esc(S.config.currency.code)})</label><input class="fi wide" id="p-price" name="price" inputmode="decimal" value="${isNew ? '' : toMajor(p.price)}" required></div>
      <div><label class="fl" for="p-old">Old price, if on offer</label><input class="fi wide" id="p-old" name="oldPrice" inputmode="decimal" value="${p.oldPrice ? toMajor(p.oldPrice) : ''}"></div>
      <div><label class="fl" for="p-stock">Stock</label><input class="fi wide" id="p-stock" name="stock" type="number" min="0" value="${p.stock}"></div>
      <div><label class="fl" for="p-re">Warn below</label><input class="fi wide" id="p-re" name="reorderLevel" type="number" min="0" value="${p.reorderLevel}"></div></div>
      <label class="fl">Picture</label>${pictureBox(p, isNew)}
      <details style="margin-top:8px"><summary class="sec" style="font-size:13px;cursor:pointer">Or use a picture address from the internet</summary>
        <input class="fi wide" style="margin-top:6px" id="p-img" name="imageUrl" type="url" aria-label="Picture address" placeholder="https://…" value="${esc(p.imageUrl && !p.imageUrl.startsWith('/') ? p.imageUrl : '')}" data-keep="${esc(p.imageUrl || '')}"></details>
      <div class="row" style="margin-top:14px"><span style="flex:1">Visible to customers</span><input type="checkbox" name="visible" ${p.visible ? 'checked' : ''} aria-label="Visible to customers" style="width:20px;height:20px"></div>
      <button class="btn" style="margin-top:18px" type="submit">${isNew ? 'Add product' : 'Save'}</button></form>`);
  }

  function openCategory() {
    openDrawer(`${head('New category')}<form data-form="category" class="card pad"><label class="fl" for="c-name">Name</label><input class="fi wide" id="c-name" name="name" maxlength="60" required autofocus>
      <label class="fl" for="c-tint">Colour of the tile in the app</label><input id="c-tint" name="tint" type="color" value="#E8EBE0" style="width:64px;height:40px;border:0;background:none">
      <button class="btn" style="margin-top:18px" type="submit">Add category</button></form>`);
  }

  // ---- products from Excel
  const HEADERS = {
    id: ['id', 'sku', 'code', 'barcode', 'article', 'item code'],
    name: ['name', 'product', 'product name', 'description'],
    category: ['category', 'group', 'department'],
    unit: ['unit', 'size', 'pack'],
    price: ['price', 'sale price', 'selling price'],
    oldPrice: ['old price', 'oldprice', 'was', 'regular price'],
    stock: ['stock', 'qty', 'quantity', 'on hand'],
    visible: ['visible', 'active', 'show'],
    imageUrl: ['image', 'image url', 'imageurl', 'picture', 'photo'],
  };
  const yes = (v) => (typeof v === 'boolean' ? v : /^(yes|y|true|1|x|ja)$/i.test(String(v).trim()) ? true : /^(no|n|false|0|nein)$/i.test(String(v).trim()) ? false : undefined);

  /** Turns the sheet into product rows; mistakes the server cannot see (a price that is not a number) are noted here. */
  function planImport(rows) {
    const head = (rows[0] || []).map((h) => String(h).toLowerCase().replace(/\(.*?\)/g, '').replace(/\s+/g, ' ').trim());
    const col = Object.fromEntries(Object.entries(HEADERS).map(([key, names]) => [key, head.findIndex((h) => names.includes(h))]));
    if (col.name < 0 && col.id < 0) throw new Error('The first row must name the columns, at least "Name" or "ID".');
    const items = [];
    const errors = [];
    rows.slice(1).forEach((cells, i) => {
      const line = i + 2;
      const get = (key) => (col[key] >= 0 ? cells[col[key]] : undefined);
      if (!cells || cells.every((c) => String(c ?? '').trim() === '')) return;
      const row = { line };
      for (const key of ['id', 'name', 'category', 'unit', 'imageUrl']) {
        const v = get(key);
        if (v != null && String(v).trim() !== '') row[key] = String(v).trim();
      }
      for (const key of ['price', 'oldPrice']) {
        const v = get(key);
        if (v == null || String(v).trim() === '') continue;
        // "12.50", "12,50", "AED 12.50" are fine; "abc" is not.
        const cleaned = String(v).replace(/aed|dhs?/gi, '').replace(/\s+/g, '').replace(',', '.');
        const n = typeof v === 'number' ? v : /^\d+(\.\d+)?$/.test(cleaned) ? Number(cleaned) : NaN;
        if (!Number.isFinite(n) || n < 0) errors.push({ line, message: `"${key === 'price' ? 'Price' : 'Old price'}" is not a number.` });
        else row[key] = toMinor(n);
      }
      const stock = get('stock');
      if (stock != null && String(stock).trim() !== '') {
        const n = Number(String(stock).replace(',', '.'));
        if (!Number.isInteger(n) || n < 0) errors.push({ line, message: '"Stock" must be a whole number.' });
        else row.stock = n;
      }
      const visible = get('visible');
      if (visible != null && String(visible).trim() !== '') row.visible = yes(visible);
      items.push(row);
    });
    return { items, errors };
  }

  async function sendImport(items, dryRun) {
    const total = { created: 0, updated: 0, newCategories: [], errors: [] };
    for (let i = 0; i < items.length; i += 1000) {
      const r = await api('POST', '/v1/owner/products/import', { rows: items.slice(i, i + 1000), dryRun });
      total.created += r.created;
      total.updated += r.updated;
      total.newCategories.push(...r.newCategories);
      total.errors.push(...r.errors);
    }
    return total;
  }

  function openImport(message = '') {
    const plan = S.importPlan;
    const summary = plan ? `<div class="card pad" style="margin-top:12px"><h3 class="h2" style="margin-bottom:6px">${esc(plan.file)}</h3>
      ${plan.errors.length ? `<div class="note bad" style="margin-bottom:10px">${ic('alert', 18)}<span>${plan.errors.length} ${plan.errors.length === 1 ? 'line needs' : 'lines need'} a fix. Nothing was saved. Correct the file and choose it again.</span></div>
        <ul class="errs">${plan.errors.slice(0, 60).map((e) => `<li><b>Line ${e.line}</b>: ${esc(e.message)}</li>`).join('')}${plan.errors.length > 60 ? `<li>… and ${plan.errors.length - 60} more</li>` : ''}</ul>`
      : `<dl class="dlist"><dt>New products</dt><dd>${plan.created}</dd><dt>Changed products</dt><dd>${plan.updated}</dd>${plan.newCategories.length ? `<dt>New categories</dt><dd>${esc(plan.newCategories.join(', '))}</dd>` : ''}</dl>
        <button class="btn" style="margin-top:14px" data-a="runImport">${ic('check', 18)} Import ${plan.created + plan.updated} products</button>`}</div>` : '';
    openDrawer(`${head('Import products from Excel')}<div class="card pad">
      <p style="font-size:14px">The first row names the columns. Columns the shop knows:</p>
      <p class="sec" style="font-size:13px;margin-top:6px"><b>ID</b> (article number or barcode) · <b>Name</b> · <b>Category</b> · <b>Unit</b> (1 kg, 6 pieces) · <b>Price</b> · <b>Old price</b> · <b>Stock</b> · <b>Visible</b> (yes/no) · <b>Image</b> (https address)</p>
      <p class="sec" style="font-size:13px;margin-top:6px">A new product needs name, category, unit and price. For a product that exists already (same ID), only the filled-in cells change, so a file with just ID and Stock updates the stock. New categories are created.</p>
      <div class="row" style="margin-top:14px;flex-wrap:wrap"><label class="btn" for="imp-file" tabindex="0">${ic('upload', 18)} Choose Excel or CSV file</label>
        <input id="imp-file" type="file" accept=".xlsx,.csv,.txt" data-file="import" class="vh">
        <button class="btn ghost" data-a="exportProducts">${ic('download', 18)} Current products as Excel</button></div>
      ${message ? `<p style="margin-top:10px;font-size:14px">${esc(message)}</p>` : ''}</div>${summary}`);
  }

  async function readImport(file) {
    if (!file) return;
    try {
      const rows = await window.Sheet.read(file);
      const { items, errors } = planImport(rows);
      if (!items.length) { S.importPlan = null; openImport('The file has no product rows.'); return; }
      openImport('Checking …');
      const check = await sendImport(items, true);
      // One message per line is enough: a line with a mistake found here is not judged again by the server.
      const local = new Set(errors.map((e) => e.line));
      const all = [...errors, ...check.errors.filter((e) => !local.has(e.line))].sort((a, b) => a.line - b.line);
      S.importPlan = { file: file.name, items, errors: all, created: check.created, updated: check.updated, newCategories: check.newCategories };
      openImport();
    } catch (error) {
      S.importPlan = null;
      openImport(error.message);
    }
  }

  function exportProducts() {
    const rows = [['ID', 'Name', 'Category', 'Unit', `Price (${S.config.currency.code})`, 'Old price', 'Stock', 'Visible', 'Image']];
    for (const p of S.products) {
      rows.push([p.id, p.name, catName(p.categoryId), p.unit, p.price / 10 ** decimals(), p.oldPrice ? p.oldPrice / 10 ** decimals() : '', p.stock, p.visible ? 'yes' : 'no', p.imageUrl && !p.imageUrl.startsWith('/') ? p.imageUrl : '']);
    }
    const day = shopTime(new Date().toISOString()).toISOString().slice(0, 10);
    download(window.Sheet.writeXlsx(rows, 'Products'), `products-${day}.xlsx`);
  }

  // ---- one invoice (printable; "Save as PDF" in the print window makes a PDF)
  function openInvoice(id) {
    const i = S.invoiceById.get(Number(id));
    if (!i) return;
    const m = (amount) => `${i.currency} ${(amount / 10 ** i.decimals).toFixed(i.decimals)}`;
    const d = shopTime(i.issuedAt);
    const date = `${d.getUTCDate()} ${'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split(' ')[d.getUTCMonth()]} ${d.getUTCFullYear()}, ${clock(i.issuedAt)}`;
    openDrawer(`<div class="row no-print" style="margin-bottom:12px"><span style="flex:1"></span><button class="btn ghost sm" data-a="print">${ic('print', 16)} Print or save as PDF</button><button class="x" data-a="close" aria-label="Close">${ic('x', 18)}</button></div>
      <article class="invoice card pad">
        <h2 class="d" style="font-size:22px">${esc(i.title)}</h2>
        <dl class="dlist" style="margin-top:8px"><dt>Number</dt><dd><b>${esc(i.number)}</b></dd><dt>Date</dt><dd>${date}</dd>${i.orderCode ? `<dt>Order</dt><dd>${esc(i.orderCode)}</dd>` : ''}${i.reason ? `<dt>Reason</dt><dd>${esc(i.reason)}</dd>` : ''}</dl>
        <div style="margin-top:12px;font-size:14px"><b>${esc(i.seller.name)}</b><br>${esc(i.seller.address)}${i.seller.trn ? `<br>TRN ${esc(i.seller.trn)}` : ''}${i.seller.phone ? `<br>${esc(i.seller.phone)}` : ''}</div>
        <table class="tbl items" style="margin-top:12px"><thead><tr><th>Item</th><th class="num">Qty</th><th class="num">Price</th><th class="num">Amount</th></tr></thead><tbody>
          ${i.lines.map((l) => `<tr><td style="white-space:normal">${esc(l.name)} <span class="sec">${esc(l.unit)}</span>${l.quantity < l.ordered ? `<br><span class="sec" style="font-size:12px">ordered ${qty(l.ordered)}</span>` : ''}</td><td class="num">${qty(l.quantity)}</td><td class="num">${m(l.unitPrice)}</td><td class="num">${m(l.amount)}</td></tr>`).join('')}
          ${i.deliveryFee ? `<tr><td>Delivery</td><td></td><td></td><td class="num">${m(i.deliveryFee)}</td></tr>` : ''}
          ${i.vatRate ? `<tr><td class="sec">Total without VAT</td><td></td><td></td><td class="num">${m(i.net)}</td></tr><tr><td class="sec">VAT ${i.vatRate} %</td><td></td><td></td><td class="num">${m(i.vat)}</td></tr>` : ''}
          <tr><td><b>${i.kind === 'credit' ? 'Credited' : 'Total'}${i.vatRate ? ' incl. VAT' : ''}</b></td><td></td><td></td><td class="num"><b>${m(i.total)}</b></td></tr></tbody></table>
        ${i.vatRate ? '' : '<p class="sec" style="font-size:12px;margin-top:10px">The seller is not registered for VAT.</p>'}
      </article>
      ${i.orderId ? `<button class="btn ghost sm no-print" style="margin-top:12px" data-a="order" data-v="${i.orderId}">Open the order</button>` : ''}`);
  }

  // ---- team member
  function openNewStaff() {
    openDrawer(`${head('New team member')}<form data-form="staff" class="card pad"><label class="fl" for="t-name">Full name</label><input class="fi wide" id="t-name" name="name" maxlength="80" required autofocus>
      <label class="fl" for="t-phone">Phone</label><input class="fi wide" id="t-phone" name="phone" type="tel" maxlength="30">
      <label class="fl" for="t-role">Role</label><select class="fi wide" id="t-role" name="role">${Object.entries(ROLES).map(([v, l]) => `<option value="${v}" ${v === 'both' ? 'selected' : ''}>${l}</option>`).join('')}</select>
      <button class="btn" style="margin-top:18px" type="submit">Create account</button></form>`);
  }
  function showPassword(staff, password) {
    openDrawer(`${head('Login for the team app', esc(staff.name))}<div class="card pad"><p>Pass these on to ${esc(staff.name.split(' ')[0])}. The password is shown only now.</p>
      <label class="fl">Staff ID</label><div class="secret">${esc(staff.staffId)}</div><label class="fl">Password</label><div class="secret">${esc(password)}</div>
      <button class="btn" style="margin-top:18px" data-a="close">Done</button></div>`);
  }
  async function openStaff(id) {
    const s = S.staff.find((x) => x.id === id);
    if (!s) return;
    let messages = [];
    try { messages = (await api('GET', `/v1/owner/staff/${id}/messages`)).messages; } catch (error) { fail(error); }
    openDrawer(`${head(esc(s.name), `${esc(s.staffId)} · ${ROLES[s.role] || ''}`)}
      <div class="card pad" style="margin-bottom:12px"><dl class="dlist"><dt>Status</dt><dd>${staffChip(s)}</dd><dt>Phone</dt><dd>${s.phone ? `<a href="tel:${esc(s.phone)}" style="text-decoration:underline">${esc(s.phone)}</a>` : '–'}</dd><dt>Open orders</dt><dd>${s.activeOrders || 0}</dd>
        <dt>Shares position</dt><dd>${s.shareLocation ? 'yes' : 'no'}</dd><dt>Last position</dt><dd>${s.location ? ago(s.location.at) : '–'}</dd></dl>
        <div class="row" style="margin-top:14px;flex-wrap:wrap"><button class="btn ghost sm" data-a="resetPw" data-v="${s.id}">New password</button><button class="btn ${s.active ? 'bad' : ''} sm" data-a="toggleStaff" data-v="${s.id}">${s.active ? 'Deactivate' : 'Activate again'}</button></div></div>
      <div class="card pad"><h3 class="h2" style="margin-bottom:6px">Messages</h3><div class="msgs" id="staff-msgs">${messages.map((m) => `<div class="msg ${m.from === 'store' ? 'me' : ''}">${esc(m.text)}<small>${m.from === 'store' ? 'You' : esc(s.name.split(' ')[0])} · ${when(m.at)}</small></div>`).join('') || '<p class="sec" style="font-size:14px">No messages yet.</p>'}</div>
        <form data-form="staffMsg" data-v="${s.id}" class="row" style="margin-top:10px"><input class="fi" style="flex:1" name="text" placeholder="Message to ${esc(s.name.split(' ')[0])}" aria-label="Message" required maxlength="1000"><button class="btn" type="submit">Send</button></form></div>`);
    const box = $('#staff-msgs');
    if (box) box.scrollTop = box.scrollHeight;
  }

  // ------------------------------------------------------------- actions
  const reloadOrders = async () => { await refresh(false); if (S.page === 'orders' && S.ofilter !== 'open') { await loadDone(); $('#order-table').innerHTML = orderTable(filteredOrders()); } };
  const ACTIONS = {
    close: closeDrawer,
    reload: () => location.reload(),
    logout: () => logout(),
    loginMode: (v) => renderLogin(v),
    go: (v) => { location.hash = v; },
    order: (v) => openOrder(Number(v)),
    staff: (v) => openStaff(Number(v)),
    product: (v) => openProduct(v),
    category: openCategory,
    newStaff: openNewStaff,
    twoStepOn: openTwoStepOn,
    twoStepOff: openTwoStepOff,
    stockAttention: () => { S.pcat = 'attention'; location.hash = 'products'; },
    importProducts: () => { S.importPlan = null; openImport(); },
    exportProducts,
    invoice: (v) => openInvoice(v),
    print: () => window.print(),
    async runImport() {
      const plan = S.importPlan;
      if (!plan || plan.errors.length) return;
      try {
        const r = await sendImport(plan.items, false);
        if (r.errors.length) { S.importPlan = { ...plan, errors: r.errors }; openImport(); return; }
        S.importPlan = null;
        await loadProducts();
        closeDrawer();
        toast(`${r.created} products added, ${r.updated} changed.`);
        if (S.page === 'products') $('#view').innerHTML = PAGE.products();
        renderNav();
      } catch (error) { fail(error); }
    },
    async removePicture(id) {
      if (!confirm('Remove the picture of this product?')) return;
      try {
        const r = await api('DELETE', `/v1/owner/products/${encodeURIComponent(id)}/image`);
        Object.assign(S.products.find((x) => x.id === id), r.product);
        openProduct(id);
        if (S.page === 'products') $('#product-table').innerHTML = productTable();
      } catch (error) { fail(error); }
    },
    async exportInvoices() {
      try {
        const response = await fetch(`${API}/v1/owner/invoices/export?from=${S.invFrom}&to=${S.invTo}`, { headers: { authorization: `Bearer ${S.token}` } });
        if (!response.ok) throw new ApiError(response.status, 'error', 'The list could not be made.');
        download(await response.blob(), `invoices-${S.invFrom}-${S.invTo}.csv`);
      } catch (error) { fail(error); }
    },
    async storeOpen() {
      const open = !S.config.open;
      if (!open && !confirm('Close the store? Customers cannot order until you open it again.')) return;
      try {
        await api('PATCH', '/v1/owner/store', { open });
        S.config.open = open;
        renderNav();
        if (S.page === 'settings' || S.page === 'overview') loadPage();
        toast(open ? 'The store is open for orders.' : 'The store is closed.');
      } catch (error) { fail(error); }
    },
    async ofilter(v) {
      S.ofilter = v;
      if (v !== 'open') { try { await loadDone(); } catch (error) { fail(error); } }
      $('#view').innerHTML = PAGE.orders();
    },
    async range(v) { S.range = v; loadPage(); },
    async visible(id) {
      const p = S.products.find((x) => x.id === id);
      try {
        const r = await api('PATCH', `/v1/owner/products/${encodeURIComponent(id)}`, { visible: !p.visible });
        Object.assign(p, r.product);
        $('#product-table').innerHTML = productTable();
      } catch (error) { fail(error); }
    },
    async assign(id) {
      const value = $('#assign').value;
      try {
        await api('POST', `/v1/owner/orders/${id}/assign`, { staffId: value ? Number(value) : null });
        toast('Rider saved.');
        await reloadOrders();
        openOrder(Number(id));
      } catch (error) { fail(error); }
    },
    async paySync(id) {
      try { await api('POST', `/v1/owner/orders/${id}/payment/sync`); openOrder(Number(id)); } catch (error) { fail(error); }
    },
    async resetPw(id) {
      const s = S.staff.find((x) => x.id === Number(id));
      if (!confirm(`Give ${s.name} a new password? The old one stops working at once.`)) return;
      try { showPassword(s, (await api('POST', `/v1/owner/staff/${id}/reset-password`)).oneTimePassword); } catch (error) { fail(error); }
    },
    async toggleStaff(id) {
      const s = S.staff.find((x) => x.id === Number(id));
      if (s.active && !confirm(`Deactivate ${s.name}? The account is logged out at once.`)) return;
      try {
        await api('PATCH', `/v1/owner/staff/${id}`, { active: !s.active });
        await refresh(false);
        openStaff(Number(id));
      } catch (error) { fail(error); }
    },
  };

  const FORMS = {
    async login(form) {
      const f = new FormData(form);
      try {
        const r = await api('POST', '/v1/owner/login', { email: f.get('email'), password: f.get('password'), ...(f.get('code') ? { code: f.get('code') } : {}) });
        S.token = r.token;
        S.owner = r.owner;
        store.set('owner-token', r.token);
        store.set('owner', JSON.stringify(r.owner));
        startApp();
      } catch (error) {
        if (error.code === 'code_required') renderLogin('code', '', { email: f.get('email'), password: f.get('password') });
        else renderLogin(f.get('code') ? 'code' : 'login', error.message, f.get('code') ? { email: f.get('email'), password: f.get('password') } : {});
      }
    },
    async setup(form) {
      const f = new FormData(form);
      try {
        await api('POST', '/v1/setup', { setupKey: f.get('setupKey'), name: f.get('name'), email: f.get('email'), password: f.get('password') });
        renderLogin('login', '✓ Login created. Please log in.');
      } catch (error) { renderLogin('setup', error.message); }
    },
    async store(form) {
      const f = new FormData(form);
      try {
        await api('PATCH', '/v1/owner/store', { name: f.get('name'), deliveryFee: toMinor(f.get('fee')), freeDeliveryFrom: toMinor(f.get('freeFrom')) });
        await refresh(false);
        toast('Saved.');
        loadPage();
      } catch (error) { fail(error); }
    },
    async refund(form) {
      const f = new FormData(form);
      const amount = toMinor(f.get('amount'));
      if (!(amount > 0)) { toast('Please enter an amount.'); return; }
      if (!confirm(`Refund ${money(amount)} to the customer's card?`)) return;
      try {
        await api('POST', `/v1/owner/orders/${form.dataset.v}/refund`, { amount, reason: f.get('reason') });
        toast('Refunded.');
        openOrder(Number(form.dataset.v));
      } catch (error) { fail(error); }
    },
    async cancel(form) {
      if (!confirm('Cancel this order?')) return;
      try {
        await api('POST', `/v1/owner/orders/${form.dataset.v}/cancel`, { reason: new FormData(form).get('reason') || undefined });
        toast('Order cancelled.');
        await reloadOrders();
        openOrder(Number(form.dataset.v));
      } catch (error) { fail(error); }
    },
    async product(form) {
      const f = new FormData(form);
      const id = form.dataset.v;
      const slug = (text) => String(text).toLowerCase().normalize('NFKD').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 60);
      const body = {
        name: f.get('name'), categoryId: f.get('categoryId'), unit: f.get('unit'), price: toMinor(f.get('price')),
        oldPrice: f.get('oldPrice') ? toMinor(f.get('oldPrice')) : null, stock: Number(f.get('stock') || 0), reorderLevel: Number(f.get('reorderLevel') || 0),
        visible: f.get('visible') === 'on',
      };
      // Only a changed picture address is sent, so an uploaded picture stays.
      const address = String(f.get('imageUrl') || '').trim();
      const before = form.querySelector('#p-img')?.dataset.keep || '';
      if (address !== (before.startsWith('/') ? '' : before)) body.imageUrl = address || null;
      if (!(body.price >= 0) || Number.isNaN(body.price)) { toast('Please enter a valid price.'); return; }
      try {
        if (id) await api('PATCH', `/v1/owner/products/${encodeURIComponent(id)}`, body);
        else await api('POST', '/v1/owner/products', { ...body, id: f.get('id') || slug(body.name) });
        await loadProducts();
        closeDrawer();
        toast(id ? 'Saved.' : 'Product added.');
        if (S.page === 'products') $('#view').innerHTML = PAGE.products();
      } catch (error) { fail(error); }
    },
    async category(form) {
      const f = new FormData(form);
      try {
        await api('POST', '/v1/owner/categories', { name: f.get('name'), tint: f.get('tint') });
        await loadProducts();
        closeDrawer();
        toast('Category added.');
        if (S.page === 'products') $('#view').innerHTML = PAGE.products();
      } catch (error) { fail(error); }
    },
    async staff(form) {
      const f = new FormData(form);
      try {
        const r = await api('POST', '/v1/owner/staff', { name: f.get('name'), phone: f.get('phone'), role: f.get('role') });
        await refresh(false);
        showPassword(r.staff, r.oneTimePassword);
      } catch (error) { fail(error); }
    },
    async twoStepConfirm(form) {
      try {
        await api('POST', '/v1/owner/2fa/confirm', { code: new FormData(form).get('code') });
        closeDrawer();
        toast('Two-step login is on.');
        loadPage();
      } catch (error) { fail(error); }
    },
    async twoStepOff(form) {
      const f = new FormData(form);
      try {
        await api('POST', '/v1/owner/2fa/off', { password: f.get('password'), code: f.get('code') });
        closeDrawer();
        toast('Two-step login is off.');
        loadPage();
      } catch (error) { fail(error); }
    },
    async privacyRun(form) {
      const weeks = Number(new FormData(form).get('weeks'));
      if (!confirm(`Delete name, phone, address and chat of all finished orders older than ${weeks} weeks? This cannot be undone.`)) return;
      try {
        const r = await api('POST', '/v1/owner/privacy/run', { weeks });
        toast(`${r.removed} orders made anonymous.`);
        loadPage();
      } catch (error) { fail(error); }
    },
    async invRange(form) {
      const f = new FormData(form);
      S.invFrom = f.get('from');
      S.invTo = f.get('to');
      loadPage();
    },
    async staffMsg(form) {
      const f = new FormData(form);
      try {
        await api('POST', `/v1/owner/staff/${form.dataset.v}/messages`, { text: f.get('text') });
        openStaff(Number(form.dataset.v));
      } catch (error) { fail(error); }
    },
  };

  document.addEventListener('click', (event) => {
    const target = event.target.closest('[data-a]');
    if (!target || target.tagName === 'FORM') return;
    const action = ACTIONS[target.dataset.a];
    if (!action) return;
    event.preventDefault();
    action(target.dataset.v);
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') closeDrawer();
    if (event.key === 'Enter' && event.target.matches('tr[data-a]')) event.target.click();
    if ((event.key === 'Enter' || event.key === ' ') && event.target.matches('label[for]')) { event.preventDefault(); event.target.click(); }
  });
  document.addEventListener('submit', (event) => {
    const form = event.target.closest('form[data-form]');
    if (!form) return;
    event.preventDefault();
    FORMS[form.dataset.form]?.(form);
  });
  document.addEventListener('input', (event) => {
    const key = event.target.dataset?.input;
    if (!key) return;
    S[key] = event.target.value;
    if (key === 'oq') $('#order-table').innerHTML = orderTable(filteredOrders());
    if (key === 'pq' || key === 'pcat') $('#product-table').innerHTML = productTable();
  });
  document.addEventListener('change', async (event) => {
    const fileKind = event.target.dataset?.file;
    if (fileKind === 'picture') { uploadPicture(event.target.dataset.v, event.target.files[0]); return; }
    if (fileKind === 'import') { readImport(event.target.files[0]); return; }
    const id = event.target.dataset?.stock;
    if (!id) return;
    const stock = Number(event.target.value);
    if (!Number.isInteger(stock) || stock < 0) { toast('Stock must be a whole number.'); return; }
    try {
      const r = await api('PATCH', `/v1/owner/products/${encodeURIComponent(id)}`, { stock });
      Object.assign(S.products.find((p) => p.id === id), r.product);
      $('#product-table').innerHTML = productTable();
      renderNav();
      toast('Stock saved.');
    } catch (error) { fail(error); }
  });

  boot();
})();

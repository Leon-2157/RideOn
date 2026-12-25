#!/usr/bin/env node
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { execFileSync } from 'node:child_process';

function loadEnvFile(path = '.env') {
  const out = {};
  if (!fs.existsSync(path)) return out;
  for (const rawLine of fs.readFileSync(path, 'utf8').split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#') || !line.includes('=')) continue;
    const idx = line.indexOf('=');
    const k = line.slice(0, idx).trim();
    const v = line.slice(idx + 1).trim().replace(/^['"]|['"]$/g, '');
    out[k] = v;
  }
  return out;
}

const env = { ...loadEnvFile('.env'), ...process.env };
const BASE = (env.RIDEON_BASE_URL || 'http://localhost:8088').replace(/\/+$/, '');
const ADMIN_EMAIL = env.ADMIN_LOGIN_EMAIL || 'admin@rideon.my.id';
const ADMIN_PASSWORD = env.ADMIN_LOGIN_PASSWORD || 'RideOnAdmin2026!';
const PAYG_SECRET = env.PAYG_WEBHOOK_SECRET || 'rideon-payg-internal-secret';

async function req(method, path, { token, headers = {}, body } = {}) {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: {
      ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  return { status: res.status, data };
}

const results = [];
async function check(name, fn) {
  const t0 = Date.now();
  try {
    await fn();
    results.push({ name, ok: true, ms: Date.now() - t0 });
    console.log(`[PASS] ${name} (${Date.now() - t0}ms)`);
  } catch (err) {
    results.push({ name, ok: false, ms: Date.now() - t0, err: err?.message || String(err) });
    console.error(`[FAIL] ${name}: ${err?.message || err}`);
  }
}

async function main() {
  // 0. Login Admin
  const adminLogin = await req('POST', '/v1/auth/login', {
    body: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  assert.equal(adminLogin.status, 200, `Admin login failed: ${JSON.stringify(adminLogin.data)}`);
  const adminToken = adminLogin.data.token;
  assert.ok(adminToken, 'Admin JWT missing');

  // 1. /ai/providers auth (401 without token vs 200 with admin token)
  await check('1. /ai/providers auth (401 tanpa token vs 200 Admin)', async () => {
    const unauth = await req('GET', '/ai/providers');
    assert.equal(unauth.status, 401, `Expected 401, got ${unauth.status}`);
    const auth = await req('GET', '/ai/providers', { token: adminToken });
    assert.equal(auth.status, 200, `Expected 200, got ${auth.status}`);
    assert.ok(Array.isArray(auth.data?.providers), 'providers array expected');
  });

  // 2. Tarif FLEX_SEND + extra_stop_fee
  await check('2. Tarif FLEX_SEND + extra_stop_fee', async () => {
    const baseEst = await req('POST', '/v1/orders/estimate', {
      body: {
        service_type: 'FLEX_SEND',
        pickup_lat: -6.2,
        pickup_lng: 106.8,
        dropoff_lat: -6.21,
        dropoff_lng: 106.81,
        extra_stops: 0,
      },
    });
    assert.equal(baseEst.status, 200, `Estimate 0 stops failed: ${JSON.stringify(baseEst.data)}`);
    assert.equal(baseEst.data.extra_stop_fee, 0);

    const twoStopsEst = await req('POST', '/v1/orders/estimate', {
      body: {
        service_type: 'FLEX_SEND',
        pickup_lat: -6.2,
        pickup_lng: 106.8,
        dropoff_lat: -6.21,
        dropoff_lng: 106.81,
        extra_stops: 2,
      },
    });
    assert.equal(twoStopsEst.status, 200);
    assert.ok(twoStopsEst.data.extra_stop_fee > 0, `Expected extra_stop_fee > 0, got ${twoStopsEst.data.extra_stop_fee}`);
    assert.ok(
      twoStopsEst.data.delivery_fee > baseEst.data.delivery_fee,
      'delivery_fee with 2 extra stops must exceed 0 stops',
    );
  });

  // 6 & 4. Register Customer -> cek di /v1/admin/registrations + simpan fcm_token
  const runSuffix = Date.now().toString().slice(-6);
  const custEmail = `r6e2e_${runSuffix}@rideon.my.id`;
  const custPhone = `081299${runSuffix}`;
  let custToken = '';
  let custId = '';

  await check('6. Registrasi Customer tampil di /v1/admin/registrations', async () => {
    const reg = await req('POST', '/v1/auth/register', {
      body: {
        name: `Customer R6 ${runSuffix}`,
        email: custEmail,
        phone: custPhone,
        password: 'Password123!',
        role: 'CUSTOMER',
      },
    });
    assert.equal(reg.status, 201, `Register failed (${reg.status}): ${JSON.stringify(reg.data)}`);
    custToken = reg.data.token;
    custId = reg.data.user?.id;
    assert.ok(custToken && custId, 'Customer token/id missing');

    const adminRegs = await req('GET', '/v1/admin/registrations', { token: adminToken });
    assert.equal(adminRegs.status, 200);
    const list = adminRegs.data?.registrations || adminRegs.data?.items || [];
    const found = list.some((r) => r.email === custEmail || r.user_id === custId || r.id === custId);
    assert.ok(found, `Customer ${custEmail} not found in /v1/admin/registrations`);
  });

  await check('4. fcm_token tersimpan di MySQL via PATCH /v1/auth/me', async () => {
    const fcmVal = `r6-test-fcm-${runSuffix}`;
    const upd = await req('PATCH', '/v1/auth/me', {
      token: custToken,
      body: { fcm_token: fcmVal },
    });
    assert.equal(upd.status, 200, `PATCH /v1/auth/me failed: ${JSON.stringify(upd.data)}`);
    const sqlOut = execFileSync(
      'podman',
      [
        'exec',
        'rideon_mysql_1',
        'sh',
        '-c',
        `mysql -N -B -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE" -e "SELECT fcm_token FROM users WHERE id='${custId}'"`,
      ],
      { encoding: 'utf8' },
    ).trim();
    assert.equal(sqlOut, fcmVal, `Expected fcm_token=${fcmVal} in MySQL, got ${sqlOut}`);
  });

  // 3. QRIS CREATED -> payg webhook -> WAITING_STORE_CONFIRM (tanpa double QRIS)
  await check('3. QRIS CREATED -> payg webhook -> WAITING_STORE_CONFIRM (tanpa double QRIS)', async () => {
    const menusRes = await req('GET', '/v1/menus');
    assert.equal(menusRes.status, 200);
    const menus = menusRes.data?.menus || [];
    assert.ok(menus.length > 0, `No menu items found in /v1/menus: ${JSON.stringify(menusRes.data)}`);
    const menuItem = menus[0];

    const orderPayload = {
      service_type: 'FLEX_FOOD',
      payment_method: 'QRIS',
      store_id: menuItem.store_id,
      pickup_address: menuItem.store_address || 'Alamat Toko',
      pickup_lat: menuItem.lat || 5.18,
      pickup_lng: menuItem.lng || 97.14,
      dropoff_address: 'Alamat Tujuan Uji R6',
      dropoff_lat: (menuItem.lat || 5.18) + 0.008,
      dropoff_lng: (menuItem.lng || 97.14) + 0.008,
      items: [{ menu_item_id: menuItem.id, name: menuItem.name, unit_price: menuItem.price || 15000, qty: 1 }],
    };

    const created = await req('POST', '/v1/orders', { token: custToken, body: orderPayload });
    assert.equal(created.status, 201, `Create order failed: ${JSON.stringify(created.data)}`);
    const order = created.data?.order || created.data;
    const orderId = order.id;
    assert.equal(order.status, 'CREATED', `Expected initial status CREATED, got ${order.status}`);
    assert.ok(created.data?.qris || order.qris_reference_id, 'Expected QRIS payload on order creation');

    // Pastikan hanya 1 transaksi QRIS terbentuk untuk order_id ini (tanpa double QRIS)
    const qrisCount = execFileSync(
      'podman',
      [
        'exec',
        'rideon_mysql_1',
        'sh',
        '-c',
        `mysql -N -B -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE" -e "SELECT COUNT(*) FROM qris_transactions WHERE order_id='${orderId}'"`,
      ],
      { encoding: 'utf8' },
    ).trim();
    assert.equal(qrisCount, '1', `Expected exactly 1 qris_transactions row, got ${qrisCount}`);

    const refId = created.data?.qris?.reference_id || order.qris_reference_id;
    const amount = created.data?.qris?.amount || order.total_customer_pay;

    // Simulate payg webhook
    const wh = await req('POST', '/pay/webhook/macrodroid', {
      headers: { 'X-PayG-Secret': PAYG_SECRET },
      body: {
        reference_id: refId,
        amount,
        verified_by: 'r6-e2e-verify',
      },
    });
    assert.equal(wh.status, 200, `payg webhook failed: ${JSON.stringify(wh.data)}`);

    const detail = await req('GET', `/v1/orders/${orderId}`, { token: custToken });
    assert.equal(detail.status, 200);
    const updatedOrder = detail.data?.order || detail.data;
    assert.equal(
      updatedOrder.status,
      'WAITING_STORE_CONFIRM',
      `Expected WAITING_STORE_CONFIRM after QRIS paid, got ${updatedOrder.status}`,
    );
  });

  // 5. Web Admin CRUD Promo
  await check('5. Web Admin CRUD Promo (/v1/promotions)', async () => {
    const code = `R6TEST${runSuffix}`;
    const createRes = await req('POST', '/v1/promotions', {
      token: adminToken,
      body: {
        code,
        title: `Promo Uji R6 ${runSuffix}`,
        discount_type: 'FIXED',
        discount_value: 5000,
        min_order_amount: 15000,
        is_active: true,
      },
    });
    assert.equal(createRes.status, 201, `Create promo failed: ${JSON.stringify(createRes.data)}`);
    const promoId = createRes.data?.promotion?.id || createRes.data?.id;
    assert.ok(promoId, 'Promo ID missing');

    const listRes = await req('GET', '/v1/promotions', { token: adminToken });
    assert.equal(listRes.status, 200);
    const promos = listRes.data?.promotions || listRes.data?.items || [];
    assert.ok(promos.some((p) => p.id === promoId || p.code === code), 'Created promo not found in list');

    const delRes = await req('DELETE', `/v1/promotions/${promoId}`, { token: adminToken });
    assert.equal(delRes.status, 200, `Delete promo failed: ${JSON.stringify(delRes.data)}`);
  });

  const failed = results.filter((r) => !r.ok).length;
  console.log(`\nR6 E2E Summary: ${results.length - failed}/${results.length} PASS`);
  process.exit(failed > 0 ? 1 : 0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});

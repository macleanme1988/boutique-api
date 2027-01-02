// k6 load profiles for Tasks 6 and 7: stress (ramping VUs), spike, soak.  Same workflow as workflow.js (Task 5).
// Environment: PROFILE (stress|spike|soak), BASE_URL, MAXVUS (20), SPIKEBASE (2), SOAKVUS (4), SOAKMIN (30), QUICK (1 = 10x shorter), RUN_ID, OUT_NAME
import http from 'k6/http';
import { check, group } from 'k6';

const BASE = __ENV.BASE_URL || 'http://api:8000';
const PROFILE = __ENV.PROFILE || 'stress';
const RUN = String(__ENV.RUN_ID || 'run').slice(0, 24);
const MAXVUS = Number(__ENV.MAXVUS || 20);
const SPIKEBASE = Number(__ENV.SPIKEBASE || 2);
const SOAKVUS = Number(__ENV.SOAKVUS || 4);
const SOAKMIN = Number(__ENV.SOAKMIN || 30);
const QUICK = __ENV.QUICK === '1';
const OUT = __ENV.OUT_NAME || PROFILE;
const PARAMS = { headers: { 'Content-Type': 'application/json' }, timeout: '10s' };

function secs(s) { return Math.max(5, Math.round(s * (QUICK ? 0.1 : 1))) + 's'; }
function level(f) { return Math.max(1, Math.round(MAXVUS * f)); }

function scenario() {
  if (PROFILE === 'soak') {
    return { executor: 'constant-vus', vus: SOAKVUS, duration: QUICK ? '60s' : SOAKMIN + 'm' };
  }
  const stages = PROFILE === 'spike'
    ? [{ duration: secs(60), target: SPIKEBASE }, { duration: '10s', target: MAXVUS }, { duration: secs(60), target: MAXVUS },
       { duration: '10s', target: SPIKEBASE }, { duration: secs(120), target: SPIKEBASE }, { duration: '5s', target: 0 }]
    : [{ duration: secs(90), target: level(0.25) }, { duration: secs(90), target: level(0.5) }, { duration: secs(90), target: level(0.75) },
       { duration: secs(90), target: level(1) }, { duration: secs(120), target: level(1) }, { duration: secs(30), target: 0 }];
  return { executor: 'ramping-vus', startVUs: 1, stages: stages, gracefulRampDown: '10s', gracefulStop: '15s' };
}

const sc = {}; sc[PROFILE] = scenario();
export const options = { scenarios: sc, summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'] };

export function setup() {
  const cat = http.post(`${BASE}/categories`, JSON.stringify({ name: `load-${RUN}`, description: 'k6 load test' }), PARAMS);
  if (cat.status !== 201) { throw new Error(`setup: category failed HTTP ${cat.status}: ${cat.body}`); }
  const categoryId = cat.json().id;
  const productIds = [];
  for (let i = 0; i < 20; i++) {
    const r = http.post(`${BASE}/products`, JSON.stringify({ sku: `${RUN}-${i}`, name: `Load Item ${i}`, price: '19.90', category_id: categoryId, stock_quantity: 100000000 }), PARAMS);
    if (r.status !== 201) { throw new Error(`setup: product ${i} failed HTTP ${r.status}: ${r.body}`); }
    productIds.push(r.json().id);
  }
  return { categoryId, productIds };
}

function expect(res, status, label) { check(res, { [`${label} -> ${status}`]: (r) => r.status === status }); }

export default function (data) {
  const ids = data.productIds;
  const pick = Math.floor(Math.random() * ids.length);
  group('1 landing (login stand-in)', () => { expect(http.get(`${BASE}/categories`, { timeout: '10s' }), 200, 'GET /categories'); });
  group('2 browse', () => {
    expect(http.get(`${BASE}/products?category_id=${data.categoryId}&limit=20`, { timeout: '10s' }), 200, 'GET /products');
    expect(http.get(`${BASE}/products/${ids[pick]}`, { timeout: '10s' }), 200, 'GET /products/{id}');
  });
  group('3 add to cart (search stand-in)', () => { expect(http.get(`${BASE}/search?q=Load&category_id=${data.categoryId}&limit=10`, { timeout: '10s' }), 200, 'GET /search'); });
  group('4 checkout', () => {
    const n = 1 + Math.floor(Math.random() * 3);
    const items = [];
    for (let i = 0; i < n; i++) { items.push({ product_id: ids[(pick + i) % ids.length], quantity: 1 + Math.floor(Math.random() * 2) }); }
    const body = JSON.stringify({ customer_name: 'Load Customer', customer_email: 'load@example.com', shipping_address: '12 Market Road, Bolgatanga', items });
    expect(http.post(`${BASE}/orders`, body, PARAMS), 201, 'POST /orders');
  });
}

function vals(m) { return m ? (m.values || m) : {}; }

export function handleSummary(data) {
  const m = data.metrics;
  const d = vals(m.http_req_duration), reqs = vals(m.http_reqs), failed = vals(m.http_req_failed), checks = vals(m.checks), it = vals(m.iterations), vu = vals(m.vus_max);
  const out = {
    profile: PROFILE, maxvus: MAXVUS, quick: QUICK, duration_ms: data.state ? data.state.testRunDurationMs : null,
    requests: reqs.count, rps: reqs.rate, iterations: it.count, vus_max: vu.max !== undefined ? vu.max : vu.value,
    failed_rate: failed.rate !== undefined ? failed.rate : failed.value, checks_rate: checks.rate !== undefined ? checks.rate : checks.value,
    latency_ms: { avg: d.avg, min: d.min, p50: d.med, p90: d['p(90)'], p95: d['p(95)'], p99: d['p(99)'], max: d.max },
  };
  const f = (x) => (typeof x === 'number' ? x.toFixed(1) : 'n/a');
  const text = `\n${PROFILE}: requests=${out.requests} rps=${f(out.rps)} failed=${(100 * (out.failed_rate || 0)).toFixed(2)}% p50=${f(out.latency_ms.p50)}ms p95=${f(out.latency_ms.p95)}ms p99=${f(out.latency_ms.p99)}ms max=${f(out.latency_ms.max)}ms\n`;
  const res = { stdout: text };
  res[`/results/${OUT}.summary.json`] = JSON.stringify(out, null, 2);
  return res;
}

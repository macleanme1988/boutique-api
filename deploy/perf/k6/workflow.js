// k6 workload for Tasks 5 and 6: the "shopper" workflow adapted to the Boutique API.
//
// The assignment's workflow is  Login -> Browse Products -> Add to Cart -> Checkout.
// The API has no login or cart, so the closest honest mapping is:
//   Login         -> storefront landing   GET /categories
//   Browse        -> GET /products?category_id=..   and   GET /products/{id}
//   Add to cart   -> product search       GET /search?q=Bench
//   Checkout      -> POST /orders         (creates an order and reserves stock)
//
// Environment variables:  BASE_URL (default http://api:8000), VUS (4), DURATION (60s), THINK (seconds, 0), RUN_ID, RESULT_FILE
import http from 'k6/http';
import { check, group, sleep } from 'k6';

const BASE = __ENV.BASE_URL || 'http://api:8000';
const RUN = String(__ENV.RUN_ID || 'run').slice(0, 24);
const THINK = Number(__ENV.THINK || 0);
const JSON_HEADERS = { headers: { 'Content-Type': 'application/json' } };

export const options = {
  scenarios: {
    shoppers: { executor: 'constant-vus', vus: Number(__ENV.VUS || 4), duration: __ENV.DURATION || '60s' },
  },
  summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
};

// Runs once before the load: creates a category and 20 products with a very large stock, so orders never run out of stock.
export function setup() {
  const cat = http.post(`${BASE}/categories`, JSON.stringify({ name: `bench-${RUN}`, description: 'k6 benchmark' }), JSON_HEADERS);
  if (cat.status !== 201) { throw new Error(`setup: creating the category failed with HTTP ${cat.status}: ${cat.body}`); }
  const categoryId = cat.json().id;
  const productIds = [];
  for (let i = 0; i < 20; i++) {
    const res = http.post(`${BASE}/products`, JSON.stringify({
      sku: `${RUN}-${i}`, name: `Bench Item ${i}`, price: '19.90', category_id: categoryId, stock_quantity: 100000000,
    }), JSON_HEADERS);
    if (res.status !== 201) { throw new Error(`setup: creating product ${i} failed with HTTP ${res.status}: ${res.body}`); }
    productIds.push(res.json().id);
  }
  return { categoryId, productIds };
}

function expect(res, status, label) {
  check(res, { [`${label} -> ${status}`]: (r) => r.status === status });
}

export default function (data) {
  const ids = data.productIds;
  const pick = Math.floor(Math.random() * ids.length);

  group('1 landing (login stand-in)', () => {
    expect(http.get(`${BASE}/categories`, { tags: { step: 'landing' } }), 200, 'GET /categories');
  });

  group('2 browse', () => {
    expect(http.get(`${BASE}/products?category_id=${data.categoryId}&limit=20`, { tags: { step: 'browse' } }), 200, 'GET /products');
    expect(http.get(`${BASE}/products/${ids[pick]}`, { tags: { step: 'browse' } }), 200, 'GET /products/{id}');
  });

  group('3 add to cart (search stand-in)', () => {
    expect(http.get(`${BASE}/search?q=Bench&category_id=${data.categoryId}&limit=10`, { tags: { step: 'search' } }), 200, 'GET /search');
  });

  group('4 checkout', () => {
    const lineCount = 1 + Math.floor(Math.random() * 3);
    const items = [];
    for (let i = 0; i < lineCount; i++) {
      items.push({ product_id: ids[(pick + i) % ids.length], quantity: 1 + Math.floor(Math.random() * 2) });
    }
    const body = JSON.stringify({
      customer_name: 'Bench Customer', customer_email: 'bench@example.com', shipping_address: '12 Market Road, Bolgatanga', items,
    });
    expect(http.post(`${BASE}/orders`, body, { headers: JSON_HEADERS.headers, tags: { step: 'checkout' } }), 201, 'POST /orders');
  });

  if (THINK > 0) { sleep(THINK); }
}

function vals(metric) { return metric ? (metric.values || metric) : {}; }

export function handleSummary(data) {
  const m = data.metrics;
  const d = vals(m.http_req_duration);
  const reqs = vals(m.http_reqs);
  const failed = vals(m.http_req_failed);
  const checks = vals(m.checks);
  const iters = vals(m.iterations);
  const out = {
    duration_ms: data.state ? data.state.testRunDurationMs : null,
    requests: reqs.count,
    rps: reqs.rate,
    iterations: iters.count,
    iterations_per_s: iters.rate,
    failed_rate: failed.rate !== undefined ? failed.rate : failed.value,
    checks_rate: checks.rate !== undefined ? checks.rate : checks.value,
    latency_ms: { avg: d.avg, min: d.min, p50: d.med, p90: d['p(90)'], p95: d['p(95)'], p99: d['p(99)'], max: d.max },
  };
  const f = (x) => (typeof x === 'number' ? x.toFixed(1) : 'n/a');
  const text = `\nrequests=${out.requests} rps=${f(out.rps)} failed=${(100 * (out.failed_rate || 0)).toFixed(2)}% ` +
    `p50=${f(out.latency_ms.p50)}ms p95=${f(out.latency_ms.p95)}ms p99=${f(out.latency_ms.p99)}ms\n`;
  const file = __ENV.RESULT_FILE || '/results/result.json';
  return { [file]: JSON.stringify(out, null, 2), stdout: text };
}

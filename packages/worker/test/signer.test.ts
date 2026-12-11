// RED 测试：Cloudflare Worker 预签名服务。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { handleRequest, signPut, signGet, ALLOWED_PREFIX } from '../src/index.ts';

const env = {
  R2_ACCESS_KEY_ID: 'test-access-key',
  R2_SECRET_ACCESS_KEY: 'test-secret-key-dummy-not-real',
  R2_BUCKET: 'photovault',
  R2_REGION: 'auto',
  R2_ENDPOINT: 'https://example.r2.cloudflarestorage.com',
  MAX_TTL: '900',
  APP_TOKEN: 'test',
};

function req(url: string, method = 'GET', headers: Record<string, string> = {}): Request {
  return new Request(url, { method, headers });
}

test('health 端点返回 ok', async () => {
  const res = await handleRequest(req('https://worker.test/health'), env);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: true, service: 'photovault-signer' });
});

test('PUT 签名：返回 URL 含 SigV4 参数与正确 object key', async () => {
  const hash = 'b'.repeat(64);
  const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.heic`;
  const res = await handleRequest(
    req(`https://worker.test/sign?op=put&key=${encodeURIComponent(key)}&ttl=600&size=1024`, 'GET', { Authorization: 'Bearer test' }),
    env,
  );
  assert.equal(res.status, 200);
  const body = (await res.json()) as { url: string; key: string; expiresIn: number; method: string };
  assert.equal(body.key, key);
  assert.equal(body.method, 'PUT');
  assert.equal(body.expiresIn, 600);
  const u = new URL(body.url);
  assert.ok(u.searchParams.get('X-Amz-Algorithm') === 'AWS4-HMAC-SHA256');
  assert.ok(u.searchParams.get('X-Amz-Signature'));
  assert.ok(u.pathname.includes(key));
});

test('GET 签名：method 为 GET 且 key 一致', async () => {
  const hash = 'c'.repeat(64);
  const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.mp4`;
  const res = await handleRequest(
    req(`https://worker.test/sign?op=get&key=${encodeURIComponent(key)}&ttl=300`, 'GET', { Authorization: 'Bearer test' }),
    env,
  );
  assert.equal(res.status, 200);
  const body = (await res.json()) as { method: string; key: string };
  assert.equal(body.method, 'GET');
  assert.equal(body.key, key);
});

test('拒绝非法 object key（路径穿越 / 不在白名单前缀）', async () => {
  for (const key of ['media/../secret', 'other/a.heic', '/absolute', 'media//x.heic']) {
    const res = await handleRequest(
      req(`https://worker.test/sign?op=put&key=${encodeURIComponent(key)}&ttl=300`, 'GET', { Authorization: 'Bearer test' }),
      env,
    );
    assert.equal(res.status, 400, `应拒绝非法 key: ${key}`);
  }
});

test('拒绝 TTL 越界与非数字', async () => {
  const hash = 'd'.repeat(64);
  const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.jpg`;
  for (const ttl of ['0', '-1', '99999', 'abc']) {
    const res = await handleRequest(
      req(`https://worker.test/sign?op=put&key=${encodeURIComponent(key)}&ttl=${ttl}`, 'GET', { Authorization: 'Bearer test' }),
      env,
    );
    assert.equal(res.status, 400, `应拒绝非法 ttl: ${ttl}`);
  }
});

test('拒绝未知 op', async () => {
  const hash = 'e'.repeat(64);
  const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.png`;
  const res = await handleRequest(
    req(`https://worker.test/sign?op=delete&key=${encodeURIComponent(key)}&ttl=300`, 'GET', { Authorization: 'Bearer test' }),
    env,
  );
  assert.equal(res.status, 400);
});

test('拒绝缺少授权头', async () => {
  const hash = 'f'.repeat(64);
  const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.heic`;
  const res = await handleRequest(
    req(`https://worker.test/sign?op=get&key=${encodeURIComponent(key)}&ttl=300`),
    env,
  );
  assert.equal(res.status, 401);
});

test('拒绝缺少服务端凭证（不硬编码密钥）', async () => {
  const hash = '0'.repeat(64);
  const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.heic`;
  const badEnv = { ...env, R2_SECRET_ACCESS_KEY: '' };
  const res = await handleRequest(
    req(`https://worker.test/sign?op=put&key=${encodeURIComponent(key)}&ttl=300`, 'GET', { Authorization: 'Bearer test' }),
    badEnv,
  );
  assert.equal(res.status, 500);
});

test('CORS：OPTIONS 预检返回 204 与允许头', async () => {
  const res = await handleRequest(
    req('https://worker.test/sign', 'OPTIONS', {
      Origin: 'https://app.example',
      'Access-Control-Request-Method': 'GET',
    }),
    env,
  );
  assert.equal(res.status, 204);
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), '*');
});

test('signPut / signGet 直接调用可产出签名 URL', async () => {
  const hash = '1'.repeat(64);
  const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.mov`;
  const put = await signPut(env, key, 300);
  const get = await signGet(env, key, 300);
  assert.ok(put.startsWith(env.R2_ENDPOINT));
  assert.ok(get.startsWith(env.R2_ENDPOINT));
  assert.notEqual(put, get);
});

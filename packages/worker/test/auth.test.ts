// RED 测试：M1 修复——Worker 真鉴权。
// 背景：原实现只检查 Authorization 头「存在」，任何字符串都能签发凭证。
// 新行为：配置 APP_TOKEN 后必须恒定时间比对，错误/缺失 token 一律 401。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { handleRequest, ALLOWED_PREFIX, type WorkerEnv } from '../src/index.ts';

const env: WorkerEnv = {
  R2_ACCESS_KEY_ID: 'test-access-key',
  R2_SECRET_ACCESS_KEY: 'test-secret-key-dummy',
  R2_BUCKET: 'photovault',
  R2_REGION: 'auto',
  R2_ENDPOINT: 'https://example.r2.cloudflarestorage.com',
  MAX_TTL: '900',
  APP_TOKEN: 'correct-horse-battery-staple-2026',
};

const hash = 'a'.repeat(64);
const key = `${ALLOWED_PREFIX}${hash.slice(0, 2)}/${hash}.heic`;
const signUrl = `https://worker.test/sign?op=put&key=${encodeURIComponent(key)}&ttl=300`;

function reqWithToken(token: string | null): Request {
  return new Request(signUrl, {
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}

test('正确 token 可签发', async () => {
  const res = await handleRequest(reqWithToken(env.APP_TOKEN!), env);
  assert.equal(res.status, 200);
});

test('错误 token 返回 401', async () => {
  const res = await handleRequest(reqWithToken('wrong-token'), env);
  assert.equal(res.status, 401);
});

test('缺少 Authorization 头返回 401', async () => {
  const res = await handleRequest(reqWithToken(null), env);
  assert.equal(res.status, 401);
});

test('Bearer 前缀大小写不敏感', async () => {
  const req = new Request(signUrl, { headers: { Authorization: `bearer ${env.APP_TOKEN}` } });
  const res = await handleRequest(req, env);
  assert.equal(res.status, 200);
});

test('未配置 APP_TOKEN 时拒绝所有签名请求（fail-closed）', async () => {
  const noTokenEnv = { ...env, APP_TOKEN: '' };
  const res = await handleRequest(reqWithToken('anything'), noTokenEnv);
  assert.equal(res.status, 500, '服务端未配置 token 时应 fail-closed，而非放行');
});

test('health 端点不需要鉴权', async () => {
  const res = await handleRequest(new Request('https://worker.test/health'), env);
  assert.equal(res.status, 200);
});

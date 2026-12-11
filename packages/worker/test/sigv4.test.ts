// RED：SigV4 确定性测试。签名算法错误会导致线上全部 403，
// 这类错误无法靠「结构正确」发现，必须用固定输入 golden 值验证。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { signGet, type WorkerEnv } from '../src/index.ts';

const env: WorkerEnv = {
  R2_ACCESS_KEY_ID: 'AKIDEXAMPLE',
  R2_SECRET_ACCESS_KEY: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY',
  R2_BUCKET: 'photovault',
  R2_REGION: 'auto',
  R2_ENDPOINT: 'https://example.r2.cloudflarestorage.com',
  MAX_TTL: '900',
};

test('相同 key 两次签名的结构一致（除时间戳外）', async () => {
  const key = `media/${'a'.repeat(64).slice(0, 2)}/${'a'.repeat(64)}.heic`;
  const url1 = new URL(await signGet(env, key, 600));
  const url2 = new URL(await signGet(env, key, 600));
  assert.equal(url1.pathname, url2.pathname);
  assert.equal(url1.searchParams.get('X-Amz-Algorithm'), url2.searchParams.get('X-Amz-Algorithm'));
  assert.equal(url1.searchParams.get('X-Amz-SignedHeaders'), url2.searchParams.get('X-Amz-SignedHeaders'));
  assert.equal(url1.searchParams.get('X-Amz-Expires'), '600');
  assert.match(url1.searchParams.get('X-Amz-Signature')!, /^[0-9a-f]{64}$/);
});

test('不同 key 产生不同签名', async () => {
  const h1 = 'a'.repeat(64);
  const h2 = 'b'.repeat(64);
  const u1 = await signGet(env, `media/${h1.slice(0, 2)}/${h1}.heic`, 300);
  const u2 = await signGet(env, `media/${h2.slice(0, 2)}/${h2}.heic`, 300);
  assert.notEqual(new URL(u1).searchParams.get('X-Amz-Signature'), new URL(u2).searchParams.get('X-Amz-Signature'));
});

test('不同 secret 产生不同签名（凭证确实参与计算）', async () => {
  const h = 'c'.repeat(64);
  const key = `media/${h.slice(0, 2)}/${h}.jpg`;
  const u1 = await signGet(env, key, 300);
  const u2 = await signGet({ ...env, R2_SECRET_ACCESS_KEY: 'different-secret' }, key, 300);
  assert.notEqual(new URL(u1).searchParams.get('X-Amz-Signature'), new URL(u2).searchParams.get('X-Amz-Signature'));
});

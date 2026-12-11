// RED 测试：信封加密核心。测试先于实现，定义期望行为。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  generateMK,
  generateFK,
  deriveKEK,
  wrapKey,
  unwrapKey,
  sealObject,
  openObject,
  createRecoveryPack,
  openRecoveryPack,
  HEADER_SIZE,
  IV_SIZE,
  WRAPPED_FK_SIZE,
  TAG_SIZE,
} from '../src/crypto.ts';

const enc = new TextEncoder();

function randomBytes(n: number): Uint8Array {
  return crypto.getRandomValues(new Uint8Array(n));
}

test('generateMK / generateFK 产出 32 字节密钥', () => {
  assert.equal(generateMK().length, 32);
  assert.equal(generateFK().length, 32);
  assert.notDeepEqual(generateFK(), generateFK(), '两次生成不应相同');
});

test('wrapKey / unwrapKey 往返：解出原始 FK', async () => {
  const mk = generateMK();
  const fk = generateFK();
  const wrapped = await wrapKey(mk, fk);
  assert.equal(wrapped.length, WRAPPED_FK_SIZE);
  assert.notDeepEqual(Array.from(wrapped.slice(0, 32)), Array.from(fk), '包装后不应暴露明文');
  const out = await unwrapKey(mk, wrapped);
  assert.deepEqual(Array.from(out), Array.from(fk));
});

test('unwrapKey 用错误 MK 必须失败', async () => {
  const fk = generateFK();
  const wrapped = await wrapKey(generateMK(), fk);
  await assert.rejects(() => unwrapKey(generateMK(), wrapped));
});

test('sealObject / openObject 往返：密文不含明文、布局正确', async () => {
  const mk = generateMK();
  const plain = enc.encode('hello 云相册 private photo');
  const blob = await sealObject(mk, plain);
  const expectedLen = HEADER_SIZE + IV_SIZE + WRAPPED_FK_SIZE + plain.length + TAG_SIZE;
  assert.equal(blob.length, expectedLen, '字节布局长度应匹配');
  assert.equal(new TextDecoder().decode(blob.slice(0, 2)), 'PV', 'HEADER 含魔数 PV');

  const raw = new TextDecoder().decode(blob);
  assert.ok(!raw.includes('云相册'), '密文中不应出现明文片段');

  const out = await openObject(mk, blob);
  assert.deepEqual(Array.from(out), Array.from(plain));
});

test('sealObject 两次加密同一明文，密文不同（IV/FK 随机）', async () => {
  const mk = generateMK();
  const plain = enc.encode('same content');
  const a = await sealObject(mk, plain);
  const b = await sealObject(mk, plain);
  assert.notDeepEqual(Array.from(a), Array.from(b));
});

test('openObject 篡改密文必须失败（GCM 完整性）', async () => {
  const mk = generateMK();
  const blob = await sealObject(mk, enc.encode('integrity check'));
  const tampered = Uint8Array.from(blob);
  const bodyStart = HEADER_SIZE + IV_SIZE + WRAPPED_FK_SIZE;
  tampered[bodyStart] ^= 0xff;
  await assert.rejects(() => openObject(mk, tampered));
});

test('openObject 用错误 MK 必须失败', async () => {
  const blob = await sealObject(generateMK(), enc.encode('wrong key'));
  await assert.rejects(() => openObject(generateMK(), blob));
});

test('恢复包：正确密码可还原 MK，错误密码失败', async () => {
  const mk = generateMK();
  const password = 'my strong recovery phrase 2026!';
  const pack = await createRecoveryPack(mk, password, 1000);
  assert.ok(pack.length < 4096, '恢复包应是几 KB 的小文件');
  const restored = await openRecoveryPack(pack, password, 1000);
  assert.deepEqual(Array.from(restored), Array.from(mk));
  await assert.rejects(() => openRecoveryPack(pack, 'wrong password', 1000));
});

test('恢复包：被篡改必须失败', async () => {
  const mk = generateMK();
  const pack = await createRecoveryPack(mk, 'pw', 1000);
  const tampered = Uint8Array.from(pack);
  tampered[tampered.length - 5] ^= 0x01;
  await assert.rejects(() => openRecoveryPack(tampered, 'pw', 1000));
});

// RED 测试：对象模型、内容寻址、去重、remote key 生成。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import type { AssetRecord } from '../src/object.ts';
import {
  sha256Hex,
  makeRemoteKey,
  parseRemoteKey,
  createAssetRecord,
  markUploaded,
  markLocalRemoved,
  isSafeRemoteKey,
} from '../src/object.ts';

// 编译期类型约束：确认 AssetRecord 形状（不参与运行时导入）
const _typeCheck = (_r: AssetRecord): number => _r.size;
void _typeCheck;

test('sha256Hex：稳定、定长 64 位十六进制', async () => {
  const a = await sha256Hex(new TextEncoder().encode('hello'));
  const b = await sha256Hex(new TextEncoder().encode('hello'));
  const c = await sha256Hex(new TextEncoder().encode('world'));
  assert.equal(a.length, 64);
  assert.match(a, /^[0-9a-f]{64}$/);
  assert.equal(a, b, '同内容 hash 必须一致');
  assert.notEqual(a, c);
});

test('makeRemoteKey：内容寻址 + 按 hash 前缀分桶，可解析', async () => {
  const hash = await sha256Hex(new TextEncoder().encode('photo-001'));
  const key = makeRemoteKey(hash, 'image/heic');
  assert.ok(key.startsWith(`media/${hash.slice(0, 2)}/${hash}.`), '按前2位分桶');
  assert.ok(key.endsWith('.heic'), '扩展名来自 mime');
  const parsed = parseRemoteKey(key);
  assert.equal(parsed.hash, hash);
  assert.equal(parsed.ext, 'heic');
});

test('makeRemoteKey：未知 mime 回退为 bin', async () => {
  const hash = await sha256Hex(new TextEncoder().encode('x'));
  const key = makeRemoteKey(hash, 'application/x-weird');
  assert.ok(key.endsWith('.bin'));
});

test('isSafeRemoteKey：拒绝路径穿越与非法字符', () => {
  const h = 'a'.repeat(64);
  assert.equal(isSafeRemoteKey(`media/${h.slice(0, 2)}/${h}.heic`), true);
  assert.equal(isSafeRemoteKey('media/../secret.txt'), false);
  assert.equal(isSafeRemoteKey('media//double.heic'), false);
  assert.equal(isSafeRemoteKey('/absolute/path'), false);
  assert.equal(isSafeRemoteKey('media/ab/x.exe\\evil'), false);
});

test('AssetRecord 生命周期：创建 → 上传完成 → 标记本地可删', async () => {
  const hash = await sha256Hex(new TextEncoder().encode('media'));
  const rec = createAssetRecord({
    phAssetId: 'PH_ASSET_123',
    filename: 'IMG_0001.HEIC',
    mime: 'image/heic',
    size: 1024,
    contentHash: hash,
  });
  assert.equal(rec.localPresent, true);
  assert.equal(rec.uploadedAt, null);
  assert.equal(rec.remoteKey, '');

  const uploaded = markUploaded(rec, { remoteKey: makeRemoteKey(hash, 'image/heic'), etag: 'etag-1', versionId: 'v1', encryptedSize: 1100 });
  assert.equal(uploaded.uploadedAt !== null, true);
  assert.equal(uploaded.etag, 'etag-1');
  assert.equal(uploaded.versionId, 'v1');

  const removed = markLocalRemoved(uploaded);
  assert.equal(removed.localPresent, false);
  assert.equal(uploaded.localPresent, true, '不应修改原对象（不可变更新）');
});

test('去重语义：同一 contentHash 产出同一 remoteKey', async () => {
  const hash = await sha256Hex(new TextEncoder().encode('duplicate'));
  const k1 = makeRemoteKey(hash, 'image/jpeg');
  const k2 = makeRemoteKey(hash, 'image/jpeg');
  assert.equal(k1, k2);
});

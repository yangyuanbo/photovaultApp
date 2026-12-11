/**
 * 信封加密核心（TypeScript 参考实现）
 *
 * 对齐方案 §4.1.2 / §4.3.1：
 *   - 三层密钥：KEK（恢复密码派生）→ MK（主密钥）→ FK（每文件随机）
 *   - AES-256-GCM：Web Crypto 与 Apple CryptoKit 通用，便于 Swift 端一致实现
 *   - PBKDF2-HMAC-SHA256 派生 KEK（CryptoKit 也支持），生产用高迭代次数
 *
 * 安全说明：
 *   - 本模块不接触网络、不读环境变量、不持久化数据，是纯函数式深模块。
 *   - 密钥材料只以 Uint8Array 在内存中传递，调用方负责何时清零。
 *
 * AI 置信度：85%｜依据：Web Crypto 标准 + 测试覆盖｜人工已审阅：否（需密码学审计）
 */

export const HEADER_SIZE = 8;
export const IV_SIZE = 12;
export const WRAPPED_FK_SIZE = 12 + 32 + 16; // iv(12) + ciphertext(32) + tag(16)
export const TAG_SIZE = 16;
const MK_SIZE = 32;
const FK_SIZE = 32;
const MAGIC = 'PV';
const FORMAT_VERSION = 1;

export function generateMK(): Uint8Array {
  return crypto.getRandomValues(new Uint8Array(MK_SIZE));
}

export function generateFK(): Uint8Array {
  return crypto.getRandomValues(new Uint8Array(FK_SIZE));
}

async function importRawKey(raw: Uint8Array, usages: KeyUsage[]): Promise<CryptoKey> {
  return crypto.subtle.importKey('raw', raw, { name: 'AES-GCM' }, false, usages);
}

/** PBKDF2-HMAC-SHA256 派生 KEK（与 Swift CryptoKit 的 PBKDF2 一致） */
export async function deriveKEK(
  password: string,
  salt: Uint8Array,
  iterations: number,
): Promise<CryptoKey> {
  const base = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(password),
    'PBKDF2',
    false,
    ['deriveKey'],
  );
  return crypto.subtle.deriveKey(
    { name: 'PBKDF2', salt, iterations, hash: 'SHA-256' },
    base,
    { name: 'AES-GCM', length: 256 },
    false,
    ['wrapKey', 'unwrapKey', 'encrypt', 'decrypt'],
  );
}

/** 用 MK 包裹 FK：输出 iv(12)+ciphertext(32)+tag(16) */
export async function wrapKey(mk: Uint8Array, fk: Uint8Array): Promise<Uint8Array> {
  const key = await importRawKey(mk, ['encrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(IV_SIZE));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, fk));
  const out = new Uint8Array(WRAPPED_FK_SIZE);
  out.set(iv, 0);
  out.set(ct, IV_SIZE);
  return out;
}

/** 用 MK 解开 wrapped_FK */
export async function unwrapKey(mk: Uint8Array, wrapped: Uint8Array): Promise<Uint8Array> {
  if (wrapped.length !== WRAPPED_FK_SIZE) throw new Error('invalid wrapped_FK length');
  const key = await importRawKey(mk, ['decrypt']);
  const iv = wrapped.slice(0, IV_SIZE);
  const ct = wrapped.slice(IV_SIZE);
  return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, key, ct));
}

function makeHeader(): Uint8Array {
  const h = new Uint8Array(HEADER_SIZE);
  h.set(new TextEncoder().encode(MAGIC), 0);
  h[2] = FORMAT_VERSION;
  return h;
}

function parseHeader(blob: Uint8Array): void {
  if (blob.length < HEADER_SIZE) throw new Error('blob too short');
  if (new TextDecoder().decode(blob.slice(0, 2)) !== MAGIC) throw new Error('bad magic');
  if (blob[2] !== FORMAT_VERSION) throw new Error(`unsupported version: ${blob[2]}`);
}

/**
 * 封装对象字节布局（方案 §4.1.2）：
 * [ HEADER 8B ][ IV 12B ][ wrapped_FK 60B ][ ciphertext N B ][ TAG 16B ]
 * 每文件生成独立随机 FK，FK 被 MK 包裹；云与电脑只能看到密文段。
 */
export async function sealObject(mk: Uint8Array, plaintext: Uint8Array): Promise<Uint8Array> {
  const fk = generateFK();
  const iv = crypto.getRandomValues(new Uint8Array(IV_SIZE));
  const wrappedFk = await wrapKey(mk, fk);
  const fkKey = await importRawKey(fk, ['encrypt']);
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, fkKey, plaintext));

  // Web Crypto 把 16B tag 附在密文末尾，拆出以符合对象布局
  const ct = sealed.slice(0, sealed.length - TAG_SIZE);
  const tag = sealed.slice(sealed.length - TAG_SIZE);

  const out = new Uint8Array(HEADER_SIZE + IV_SIZE + WRAPPED_FK_SIZE + ct.length + TAG_SIZE);
  let o = 0;
  out.set(makeHeader(), o); o += HEADER_SIZE;
  out.set(iv, o); o += IV_SIZE;
  out.set(wrappedFk, o); o += WRAPPED_FK_SIZE;
  out.set(ct, o); o += ct.length;
  out.set(tag, o);
  return out;
}

/** 打开对象：校验头 → MK 解 FK → GCM 解密（自动校验 TAG） */
export async function openObject(mk: Uint8Array, blob: Uint8Array): Promise<Uint8Array> {
  parseHeader(blob);
  let o = HEADER_SIZE;
  const iv = blob.slice(o, o + IV_SIZE); o += IV_SIZE;
  const wrappedFk = blob.slice(o, o + WRAPPED_FK_SIZE); o += WRAPPED_FK_SIZE;
  const tag = blob.slice(blob.length - TAG_SIZE);
  const ct = blob.slice(o, blob.length - TAG_SIZE);

  const fk = await unwrapKey(mk, wrappedFk);
  const fkKey = await importRawKey(fk, ['decrypt']);
  const sealed = new Uint8Array(ct.length + tag.length);
  sealed.set(ct, 0);
  sealed.set(tag, ct.length);
  return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, fkKey, sealed));
}

interface RecoveryPack {
  v: number;
  kdf: 'PBKDF2-HMAC-SHA256';
  iterations: number;
  salt: string; // base64
  iv: string; // base64
  sealed: string; // base64: MK 密文 + tag
}

function toB64(b: Uint8Array): string {
  let s = '';
  for (const x of b) s += String.fromCharCode(x);
  return btoa(s);
}
function fromB64(s: string): Uint8Array {
  const raw = atob(s);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}

/** 恢复包：用恢复密码派生的 KEK 加密 MK，导出可打印/可存储的小 JSON */
export async function createRecoveryPack(
  mk: Uint8Array,
  password: string,
  iterations = 600000,
): Promise<Uint8Array> {
  if (mk.length !== MK_SIZE) throw new Error('MK must be 32 bytes');
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(IV_SIZE));
  const kek = await deriveKEK(password, salt, iterations);
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, kek, mk));
  const pack: RecoveryPack = {
    v: 1,
    kdf: 'PBKDF2-HMAC-SHA256',
    iterations,
    salt: toB64(salt),
    iv: toB64(iv),
    sealed: toB64(sealed),
  };
  return new TextEncoder().encode(JSON.stringify(pack));
}

/** 从恢复包还原 MK；密码错误或包被篡改都会抛错 */
export async function openRecoveryPack(
  packBytes: Uint8Array,
  password: string,
  expectedIterations?: number,
): Promise<Uint8Array> {
  const pack = JSON.parse(new TextDecoder().decode(packBytes)) as RecoveryPack;
  if (pack.v !== 1 || pack.kdf !== 'PBKDF2-HMAC-SHA256') throw new Error('unsupported recovery pack');
  const iterations = pack.iterations;
  if (!Number.isInteger(iterations) || iterations < 1000) throw new Error('invalid iterations');
  if (expectedIterations !== undefined && iterations !== expectedIterations) {
    throw new Error('iterations mismatch');
  }
  const salt = fromB64(pack.salt);
  const iv = fromB64(pack.iv);
  const sealed = fromB64(pack.sealed);
  const kek = await deriveKEK(password, salt, iterations);
  return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, kek, sealed));
}

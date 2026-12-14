/**
 * Cloudflare Worker 签名服务（MVP）
 *
 * 职责边界（方案 §4.1）：只签发 S3 兼容存储的短时效预签名 URL，
 * 图片明文绝不经过 Worker；API Key 只存在于 Worker 环境变量。
 * 存储后端：Backblaze B2（2026-12 从 R2 切换，因 R2 开通需绑卡）。
 * 变量名仍为 R2_*（兼容现有代码），但值填 B2 的：
 *   R2_ENDPOINT=https://s3.<region>.backblazeb2.com, R2_REGION=<region 如 us-east-005>
 * B2 用 path-style 寻址（/bucket/key），与本实现的 canonicalUri 一致。
 *
 * 安全纪律：
 *   - 所有 key 必须经 isSafeRemoteKey 白名单校验（从 core 复制同款正则，避免 Worker 跨包依赖）
 *   - TTL 有上限；凭证缺失返回 500，不静默降级
 *   - M1 修复：配置 APP_TOKEN 时必须恒定时间比对（防时序攻击），错误/缺失一律 401；
 *     APP_TOKEN 未配置则 fail-closed 返回 500（不再"任何 token 都放行"）
 *
 * 验证：本地 node:test 用真实 Web Crypto 计算 SigV4，非 mock。
 * AI 置信度：82%｜依据：AWS SigV4 规范 + 本地测试｜人工已审阅：否（需真实 B2 联调）
 */

export interface WorkerEnv {
  R2_ACCESS_KEY_ID: string;
  R2_SECRET_ACCESS_KEY: string;
  R2_BUCKET: string;
  R2_REGION: string;
  R2_ENDPOINT: string;
  MAX_TTL: string;
  APP_TOKEN?: string;   // 共享密钥，存 Worker secret；未配置则 fail-closed
}

export const ALLOWED_PREFIX = 'media/';

const encoder = new TextEncoder();

function isSafeRemoteKey(key: string): boolean {
  // 与 packages/core/src/object.ts 的 parseRemoteKey 规则一致
  return /^media\/[0-9a-f]{2}\/[0-9a-f]{64}\.[a-z0-9]+$/.test(key)
    && key.slice(6, 8) === key.slice(9, 11); // 分桶前两位需与 hash 前两位一致
}

function hex(bytes: ArrayBuffer): string {
  return Array.from(new Uint8Array(bytes)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function hmac(key: CryptoKey | Uint8Array, data: string): Promise<ArrayBuffer> {
  const k = key instanceof Uint8Array
    ? await crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
    : key;
  return crypto.subtle.sign('HMAC', k, encoder.encode(data));
}

function amzDate(d: Date): string {
  return d.toISOString().replace(/[:-]|\.\d{3}/g, ''); // YYYYMMDDTHHMMSSZ
}

/** AWS Signature V4 预签名（S3 / R2 兼容） */
async function presign(
  env: WorkerEnv,
  method: 'PUT' | 'GET',
  key: string,
  expires: number,
): Promise<string> {
  const endpoint = new URL(env.R2_ENDPOINT);
  const host = endpoint.host;
  const now = new Date();
  const dateStamp = amzDate(now).slice(0, 8);
  const amz = amzDate(now);
  const region = env.R2_REGION || 'auto';
  const service = 's3';
  const scope = `${dateStamp}/${region}/${service}/aws4_request`;
  const credential = `${env.R2_ACCESS_KEY_ID}/${scope}`;

  const canonicalUri = `/${env.R2_BUCKET}/${key}`;
  const params: Array<[string, string]> = [
    ['X-Amz-Algorithm', 'AWS4-HMAC-SHA256'],
    ['X-Amz-Credential', credential],
    ['X-Amz-Date', amz],
    ['X-Amz-Expires', String(expires)],
    ['X-Amz-SignedHeaders', 'host'],
  ];
  params.sort(([a], [b]) => a.localeCompare(b));
  const canonicalQuery = params
    .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`)}`)
    .join('&');
  const canonicalRequest = [method, canonicalUri, canonicalQuery, 'host:' + host + '\n', 'host', 'UNSIGNED-PAYLOAD'].join('\n');
  const requestHash = hex(await crypto.subtle.digest('SHA-256', encoder.encode(canonicalRequest)));
  const stringToSign = ['AWS4-HMAC-SHA256', amz, scope, requestHash].join('\n');

  const kDate = await hmac(encoder.encode('AWS4' + env.R2_SECRET_ACCESS_KEY), dateStamp);
  const kRegion = await hmac(new Uint8Array(kDate), region);
  const kService = await hmac(new Uint8Array(kRegion), service);
  const kSigning = await hmac(new Uint8Array(kService), 'aws4_request');
  const signature = hex(await hmac(new Uint8Array(kSigning), stringToSign));

  return `${env.R2_ENDPOINT}${canonicalUri}?${canonicalQuery}&X-Amz-Signature=${signature}`;
}

export async function signPut(env: WorkerEnv, key: string, ttl: number): Promise<string> {
  return presign(env, 'PUT', key, ttl);
}

export async function signGet(env: WorkerEnv, key: string, ttl: number): Promise<string> {
  return presign(env, 'GET', key, ttl);
}

function json(body: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...headers },
  });
}

/**
 * 恒定时间字符串比较（防时序攻击）。
 * 长度不同也跑满全程，不提前 return；用字符码 XOR 累积差异。
 */
function constantTimeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ba = enc.encode(a);
  const bb = enc.encode(b);
  const len = Math.max(ba.length, bb.length);
  let diff = ba.length ^ bb.length;
  for (let i = 0; i < len; i++) {
    diff |= (ba[i] ?? 0) ^ (bb[i] ?? 0);
  }
  return diff === 0;
}

/** 解析 Bearer token（大小写不敏感前缀） */
function bearerToken(header: string | null): string | null {
  if (!header) return null;
  const m = /^bearer\s+(.+)$/i.exec(header.trim());
  return m ? m[1] : null;
}

export async function handleRequest(request: Request, env: WorkerEnv): Promise<Response> {
  const url = new URL(request.url);

  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, OPTIONS',
        'Access-Control-Allow-Headers': 'Authorization, Content-Type',
      },
    });
  }

  if (url.pathname === '/health') {
    return json({ ok: true, service: 'photovault-signer' });
  }

  if (url.pathname !== '/sign') return json({ error: 'not found' }, 404);

  // M1：鉴权 fail-closed。APP_TOKEN 未配置 = 服务端配置错误，拒绝所有签名请求
  if (!env.APP_TOKEN) return json({ error: 'server misconfigured' }, 500);
  const token = bearerToken(request.headers.get('Authorization'));
  if (!token || !constantTimeEqual(token, env.APP_TOKEN)) {
    return json({ error: 'unauthorized' }, 401);
  }
  if (!env.R2_ACCESS_KEY_ID || !env.R2_SECRET_ACCESS_KEY || !env.R2_BUCKET) {
    return json({ error: 'server misconfigured' }, 500);
  }

  const op = url.searchParams.get('op');
  const key = url.searchParams.get('key') ?? '';
  const ttlRaw = url.searchParams.get('ttl') ?? '';
  const ttl = Number(ttlRaw);
  const maxTtl = Number(env.MAX_TTL || '900');

  if (op !== 'put' && op !== 'get') return json({ error: 'invalid op' }, 400);
  if (!isSafeRemoteKey(key)) return json({ error: 'invalid key' }, 400);
  if (!Number.isInteger(ttl) || ttl <= 0 || ttl > maxTtl) return json({ error: 'invalid ttl' }, 400);

  const signedUrl = op === 'put' ? await signPut(env, key, ttl) : await signGet(env, key, ttl);
  return json(
    { url: signedUrl, key, expiresIn: ttl, method: op.toUpperCase() },
    200,
    { 'Access-Control-Allow-Origin': '*' },
  );
}

// Cloudflare Workers 入口
export default {
  fetch(request: Request, env: WorkerEnv): Promise<Response> {
    return handleRequest(request, env);
  },
};

/**
 * 对象模型与内容寻址（TypeScript 参考实现）
 * 对齐方案 §4.4 本地数据模型；远端 key 用内容 hash 分桶，天然去重。
 * 纯函数，无网络、无 IO。
 * AI 置信度：90%｜依据：测试覆盖｜人工已审阅：否
 */

export interface AssetRecord {
  phAssetId: string;
  filename: string;
  mime: string;
  size: number;
  contentHash: string;
  remoteKey: string;
  etag: string;
  versionId: string;
  encryptedSize: number;
  uploadedAt: string | null;
  localPresent: boolean;
}

export interface CreateAssetInput {
  phAssetId: string;
  filename: string;
  mime: string;
  size: number;
  contentHash: string;
}

export interface UploadedMeta {
  remoteKey: string;
  etag: string;
  versionId: string;
  encryptedSize: number;
}

const MIME_EXT: Record<string, string> = {
  'image/heic': 'heic',
  'image/heif': 'heif',
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'video/mp4': 'mp4',
  'video/quicktime': 'mov',
};

export async function sha256Hex(data: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', data);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** remote key: media/<hash前2位>/<hash>.<ext>，与 mime 无关的部分来自内容 */
export function makeRemoteKey(contentHash: string, mime: string): string {
  if (!/^[0-9a-f]{64}$/.test(contentHash)) throw new Error('invalid contentHash');
  const ext = MIME_EXT[mime] ?? 'bin';
  return `media/${contentHash.slice(0, 2)}/${contentHash}.${ext}`;
}

export function parseRemoteKey(key: string): { hash: string; ext: string } {
  const m = /^media\/([0-9a-f]{2})\/([0-9a-f]{64})\.([a-z0-9]+)$/.exec(key);
  if (!m || m[1] !== m[2].slice(0, 2)) throw new Error('invalid remote key');
  return { hash: m[2], ext: m[3] };
}

/** 签名前缀白名单：只允许 media/<2位>/<64位>.<ext> */
export function isSafeRemoteKey(key: string): boolean {
  try {
    parseRemoteKey(key);
    return true;
  } catch {
    return false;
  }
}

export function createAssetRecord(input: CreateAssetInput): AssetRecord {
  return {
    phAssetId: input.phAssetId,
    filename: input.filename,
    mime: input.mime,
    size: input.size,
    contentHash: input.contentHash,
    remoteKey: '',
    etag: '',
    versionId: '',
    encryptedSize: 0,
    uploadedAt: null,
    localPresent: true,
  };
}

/** 不可变更新：返回新对象，不修改入参 */
export function markUploaded(rec: AssetRecord, meta: UploadedMeta): AssetRecord {
  if (!isSafeRemoteKey(meta.remoteKey)) throw new Error('unsafe remote key');
  return {
    ...rec,
    remoteKey: meta.remoteKey,
    etag: meta.etag,
    versionId: meta.versionId,
    encryptedSize: meta.encryptedSize,
    uploadedAt: new Date().toISOString(),
  };
}

/** 标记本地副本可删（用户显式确认后调用） */
export function markLocalRemoved(rec: AssetRecord): AssetRecord {
  if (!rec.uploadedAt) throw new Error('cannot remove local before upload');
  return { ...rec, localPresent: false };
}

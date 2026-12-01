/**
 * 账号头像图（SEN-C-322）：客户端在换装间保存装扮时拍的正面头肩照，PNG，存在账号下供换设备取回、以后多人同步。
 *
 * - 每个账号只留最新一张（主键是 user_id，新的覆盖旧的）；删号随 users 行级联删除。
 * - 本版只开放读自己的：给别人读的权限留到多人卡再开。
 * - 只收 PNG，限制字节数与边长；只放行图像本身需要的块，带文字或 EXIF 的块整张拒绝，免得夹带元数据。
 * - 传输用 JSON 里的 base64：客户端现有的 HTTP 封装只发文本、只收 JSON。
 *
 * 客户端上传开关默认关（C-323 的隐私文本发布后再开），服务端接口先上线，见 docs/plans/C-322.md。
 */
import { createHash } from 'node:crypto';

export interface AvatarLimits {
  /** PNG 字节数上限。 */
  maxBytes: number;
  /** 宽、高各自的上限与下限（像素）。 */
  maxSide: number;
  minSide: number;
}

/** 客户端默认拍 256×256（assets/avatar/portrait_photo.json），一般几十 KB；上限留足余量。 */
export const DEFAULT_AVATAR_LIMITS: AvatarLimits = { maxBytes: 256 * 1024, maxSide: 512, minSide: 32 };

const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
/** 允许的块：关键块和只描述颜色、像素的辅助块；tEXt / zTXt / iTXt / eXIf / tIME 等一律不收。 */
const ALLOWED_CHUNKS = new Set(['IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'gAMA', 'cHRM', 'sRGB', 'iCCP', 'sBIT', 'pHYs', 'bKGD']);
const BASE64 = /^[A-Za-z0-9+/]*={0,2}$/;

export type AvatarParse =
  | { ok: true; png: Buffer; sha256: string; width: number; height: number }
  | { ok: false; code: 'SCHEMA' | 'IMAGE_TOO_LARGE' | 'INVALID_IMAGE' };

/** 校验一次上传：`{ png_base64 }`。 */
export function parseAvatarUpload(body: unknown, limits: AvatarLimits = DEFAULT_AVATAR_LIMITS): AvatarParse {
  const raw = (body as { png_base64?: unknown } | undefined)?.png_base64;
  if (typeof raw !== 'string' || raw.length === 0) return { ok: false, code: 'SCHEMA' };
  // 先按 base64 长度挡掉超大的，不解码。
  if (raw.length > Math.ceil(limits.maxBytes / 3) * 4) return { ok: false, code: 'IMAGE_TOO_LARGE' };
  if (raw.length % 4 !== 0 || !BASE64.test(raw)) return { ok: false, code: 'SCHEMA' };
  const png = Buffer.from(raw, 'base64');
  if (png.toString('base64') !== raw) return { ok: false, code: 'SCHEMA' };
  if (png.length > limits.maxBytes) return { ok: false, code: 'IMAGE_TOO_LARGE' };
  const size = pngSize(png);
  if (!size) return { ok: false, code: 'INVALID_IMAGE' };
  const { width, height } = size;
  if (width < limits.minSide || height < limits.minSide || width > limits.maxSide || height > limits.maxSide)
    return { ok: false, code: 'INVALID_IMAGE' };
  return { ok: true, png, sha256: createHash('sha256').update(png).digest('hex'), width, height };
}

/** PNG 的宽高；结构不对（签名、块长度越界、首块不是 IHDR、没有 IDAT、IEND 不在末尾、不认识的块）回 null。 */
export function pngSize(png: Buffer): { width: number; height: number } | null {
  if (png.length < 8 + 25 + 12 || !png.subarray(0, 8).equals(PNG_SIGNATURE)) return null;
  let offset = 8;
  let width = 0, height = 0, sawData = false, first = true;
  while (offset + 12 <= png.length) {
    const length = png.readUInt32BE(offset);
    const type = png.toString('latin1', offset + 4, offset + 8);
    const end = offset + 12 + length;
    if (length > 0x7fffffff || end > png.length || !ALLOWED_CHUNKS.has(type)) return null;
    if (first) {
      if (type !== 'IHDR' || length !== 13) return null;
      width = png.readUInt32BE(offset + 8);
      height = png.readUInt32BE(offset + 12);
      first = false;
    } else if (type === 'IHDR') return null;
    if (type === 'IDAT') sawData = true;
    if (type === 'IEND') return end === png.length && sawData && length === 0 ? { width, height } : null;
    offset = end;
  }
  return null;
}

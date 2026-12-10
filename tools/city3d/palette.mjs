// SEN-C-716: scheme B colours, palette 乙 ("暖调，让出地块色") of the C-713 colour sheet (attachment-8511, SHA-256
// e4930d54…d3a6), chosen by the owner in SEN-Q-1151. Every colour the chunk GLBs, roof gear, trees and lamps bake in is
// here; the client's lights, lamp glow and shadow strength are in CityPayload.kt.

/** Walls by height (乙: 低层 1～3 层三选一、中层 4～6 层二选一、高层 7 层以上或大体量商业二选一). */
export const WALLS = {
  low: ['#B4A690', '#BFB2A0', '#AAA3C9'], // 暖石 / 沙色 / 灰紫
  mid: ['#7E5648', '#98A3A0'], // 棕砖 / 灰绿
  high: ['#A3ABC4', '#A89AA6'], // 灰蓝 / 灰藕
};
/** A footprint at least this large counts as 大体量商业 (high-tier walls) whatever its height. */
export const BIG_FOOTPRINT_M2 = 2000;
/** Roofs: the main tone on about seven in ten, the lighter and darker one on about 15% each. */
export const ROOFS = [['#585C8E', 0.7], ['#64608A', 0.15], ['#535478', 0.15]];
/** 女儿墙压顶、屋檐描边, also the window frames and the shop-front band. */
export const TRIM = '#E2DCD6';
/** 屋顶设备（空调箱、水箱）; the darker cap a shade below it; skylights stay glass blue (not in the sheet). */
export const GEAR = { gear: '#9A98B4', gear_dark: '#8A88A4', tank: '#9A98B4', sky: '#A9C7E8' };
/** 窗 · 亮 (about 35-45% of the windows) and 窗 · 暗. */
export const WINDOW_LIT = '#FFD98C';
export const WINDOW_DARK = '#3D5A98';
/** Share of lit windows per atlas band: 35%, 40%, 45% in turn (the sheet's 35-45%). */
export const LIT_RATES = [0.35, 0.4, 0.45];
/**
 * The emissive atlas: only the faint coping rim. The models are drawn unlit (model-emissive-strength 1), so every colour
 * comes out as its base colour; W-2458 on the phone: lit windows glowing #FFD98C over their #FFD98C base came out #FFFFC0.
 */
export const GLOW = { trim: '#3A3226' };
/** Shop fronts: unlit glass is the dark window colour. */
export const SHOP = { shop: WINDOW_DARK, shop_lit: WINDOW_LIT };
/** 树 · 主色 / 亮面 / 暗面; the trunk is not in the sheet and keeps the prototype's brown. */
export const LEAVES = ['#56693F', '#6E8150', '#3B4A2E'];
export const TRUNK = '#6F513D';
/** Lamps: not in the sheet (only their ground glow, drawn by the client); the C-550 pole and head. */
export const LAMP = { pole: '#3B3F52', head: '#FFF1C8', head_glow: '#FFD690' };

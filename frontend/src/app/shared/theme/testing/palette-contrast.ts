import Lara from '@primeuix/themes/lara';

const WCAG_AA_TEXT_CONTRAST = 4.5;
const PALETTE_TOKEN = /^\{(\w+)\.(\d+)\}$/;

export function channelLuminance(channel: number): number {
  const srgb = channel / 255;
  return srgb <= 0.03928 ? srgb / 12.92 : ((srgb + 0.055) / 1.055) ** 2.4;
}

export function relativeLuminance(hex: string): number {
  const rgb = parseInt(hex.slice(1), 16);
  return (
    0.2126 * channelLuminance((rgb >> 16) & 0xff) +
    0.7152 * channelLuminance((rgb >> 8) & 0xff) +
    0.0722 * channelLuminance(rgb & 0xff)
  );
}

export function contrastWithWhite(hex: string): number {
  return (1 + 0.05) / (relativeLuminance(hex) + 0.05);
}

export function paletteHexOf(token: string): string {
  const match = PALETTE_TOKEN.exec(token);
  if (match === null) {
    throw new Error(`Expected a palette token, found ${token}`);
  }
  const [, group, shade] = match;
  const scale: object | undefined = Reflect.get(Lara.primitive ?? {}, group);
  const hex: unknown = Reflect.get(scale ?? {}, shade);
  if (typeof hex !== 'string') {
    throw new Error(`Lara has no palette color for ${token}`);
  }
  return hex;
}

/** The tokens whose shade does not reach a 4.5:1 contrast with white text. */
export function tokensBelowContrast(tokens: readonly string[]): string[] {
  return tokens.filter((token) => contrastWithWhite(paletteHexOf(token)) < WCAG_AA_TEXT_CONTRAST);
}

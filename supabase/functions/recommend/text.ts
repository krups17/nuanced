// Characters that can break a prompt line or hide what text says: C0 and C1 controls (line breaks included),
// the line and paragraph separators, and bidirectional marks, embeddings, overrides and isolates. Checked by
// code point rather than with a regex so no escape sequence can be mangled into the character itself.
function isUnsafe(codePoint: number): boolean {
  return codePoint <= 0x1f ||
    (codePoint >= 0x7f && codePoint <= 0x9f) ||
    codePoint === 0x200e || codePoint === 0x200f ||
    (codePoint >= 0x2028 && codePoint <= 0x202e) ||
    (codePoint >= 0x2066 && codePoint <= 0x2069);
}

export function hasUnsafeCharacters(text: string): boolean {
  for (const ch of text) {
    if (isUnsafe(ch.codePointAt(0)!)) return true;
  }
  return false;
}

/** Replaces each unsafe character with a space. */
export function withoutUnsafeCharacters(text: string): string {
  let out = "";
  for (const ch of text) out += isUnsafe(ch.codePointAt(0)!) ? " " : ch;
  return out;
}

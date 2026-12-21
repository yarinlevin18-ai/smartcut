import { createHash, timingSafeEqual } from "node:crypto";

/**
 * Constant-time string compare for secrets (Node runtime only).
 * Both sides are hashed first so inputs of different lengths still take the
 * same time and timingSafeEqual never throws on a length mismatch.
 */
export function safeEqual(a: string, b: string): boolean {
  const ha = createHash("sha256").update(a, "utf8").digest();
  const hb = createHash("sha256").update(b, "utf8").digest();
  return timingSafeEqual(ha, hb);
}

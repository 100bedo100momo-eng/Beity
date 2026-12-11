const FALLBACK_PREFIX = 'baytna-pin:'

export async function hashPin(pin: string): Promise<string> {
  const bytes = new TextEncoder().encode(pin)
  if (globalThis.crypto?.subtle) {
    const digest = await globalThis.crypto.subtle.digest('SHA-256', bytes)
    return Array.from(new Uint8Array(digest), (value) => value.toString(16).padStart(2, '0')).join('')
  }
  let hash = 2166136261
  for (const byte of bytes) hash = Math.imul(hash ^ byte, 16777619)
  return `${FALLBACK_PREFIX}${(hash >>> 0).toString(16)}`
}

export async function verifyPin(pin: string, expected: string): Promise<boolean> {
  return (await hashPin(pin)) === expected
}

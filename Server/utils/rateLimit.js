// Fixed-window counters held in this process. Run one API process, or move
// these counters to shared storage before running several.
function createRateLimit({ limit, windowMs, maxKeys = 10_000 }) {
  const buckets = new Map();

  return {
    // Count an attempt. Returns 0 when allowed, otherwise seconds to wait.
    take(key) {
      const now = Date.now();
      let bucket = buckets.get(key);
      if (!bucket || bucket.expires <= now) {
        buckets.delete(key);
        // Every window has the same length, so the first entries expire first.
        for (const [oldKey, old] of buckets) {
          if (old.expires > now && buckets.size < maxKeys) break;
          buckets.delete(oldKey);
        }
        bucket = { expires: now + windowMs, count: 0 };
        buckets.set(key, bucket);
      }
      if (bucket.count >= limit) return Math.ceil((bucket.expires - now) / 1000);
      bucket.count++;
      return 0;
    },
    clear(key) {
      buckets.delete(key);
    },
  };
}

module.exports = { createRateLimit };

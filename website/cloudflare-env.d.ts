declare namespace Cloudflare {
  interface Env {
    REPVEL_RELEASE?: string;
    DB?: D1Database;
    BUCKET?: R2Bucket;
  }
}

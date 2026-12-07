#!/usr/bin/env tsx
/**
 * Print (or rotate) the API token of a Hearth user without using the UI.
 *
 *   tsx scripts/mint-api-token.ts [--email=you@example.com] [--rotate]
 *
 * Defaults to SEED_USER_EMAIL. The token is printed on stdout and nothing
 * else, so it can be captured by scripts. Equivalent to "Generate token" on
 * the Export page; rotating invalidates clients using the previous token.
 */
import { config } from "dotenv";
import { randomBytes } from "crypto";
import { eq } from "drizzle-orm";

// Load env before the database module builds its pool. Inside Docker the
// variables are already in the environment; locally they come from .env.local.
config({ path: process.env.DOTENV_CONFIG_PATH ?? ".env.local", quiet: true });
config({ path: ".env", quiet: true });

const arg = (name: string) =>
  process.argv.find((a) => a.startsWith(`--${name}=`))?.slice(name.length + 3);
const email = arg("email") ?? process.env.SEED_USER_EMAIL;
const rotate = process.argv.includes("--rotate");

async function main() {
  const [{ db, pool, schema }, { logAudit }] = await Promise.all([import("@/db"), import("@/lib/api")]);
  if (!email) {
    console.error("Pass --email=<user e-mail> or set SEED_USER_EMAIL.");
    process.exit(2);
  }
  const user = await db.query.users.findFirst({ where: eq(schema.users.email, email) });
  if (!user) {
    console.error(`No Hearth user with e-mail ${email}.`);
    process.exit(1);
  }
  let token = user.apiToken;
  if (!token || rotate) {
    token = `hearth_${randomBytes(24).toString("base64url")}`;
    await db.update(schema.users).set({ apiToken: token }).where(eq(schema.users.id, user.id));
    await logAudit({ userId: user.id, action: "api_token_rotated", detail: { via: "cli" } });
  }
  process.stdout.write(`${token}\n`);
  await pool.end();
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});

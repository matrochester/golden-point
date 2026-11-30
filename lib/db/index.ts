/**
 * Server-side database access uses the Supabase service role, which
 * bypasses row level security. Game tables have no anon or authenticated
 * policies. Do not send the service role key to the browser.
 *
 * The Supabase client library is intentionally not installed in M0.
 * Later milestones should read this config and create the server client.
 */
export type SupabaseServerConfig = {
  url: string;
  serviceRoleKey: string;
};

export function readSupabaseServerConfig(
  env: NodeJS.ProcessEnv = process.env,
): SupabaseServerConfig {
  const url = env.SUPABASE_URL;
  const serviceRoleKey = env.SUPABASE_SERVICE_ROLE_KEY;

  if (!url || !serviceRoleKey) {
    throw new Error(
      "SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required for server database access.",
    );
  }

  return { url, serviceRoleKey };
}

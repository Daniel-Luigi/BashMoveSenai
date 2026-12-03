import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  try {
    const expected = Deno.env.get('BOOTSTRAP_SECRET');
    if (!expected || req.headers.get('x-bootstrap-secret') !== expected) return json({ error: 'Credencial de inicialização inválida.' }, 403);
    const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
    const { count, error: countError } = await admin.from('profiles').select('id', { count: 'exact', head: true }).eq('role', 'super_admin');
    if (countError) return json({ error: countError.message }, 500);
    if ((count ?? 0) > 0) return json({ error: 'O administrador principal já foi inicializado.' }, 409);
    const { full_name, ra, email, password } = await req.json();
    if (!full_name || !ra || !email || !password || String(password).length < 12) return json({ error: 'Informe nome, identificador, e-mail e senha com pelo menos 12 caracteres.' }, 400);
    const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { full_name } });
    if (error || !data.user) return json({ error: error?.message ?? 'Falha ao criar administrador.' }, 400);
    const { error: profileError } = await admin.from('profiles').insert({ id: data.user.id, full_name, ra: String(ra).trim(), email: String(email).toLowerCase(), role: 'super_admin' });
    if (profileError) { await admin.auth.admin.deleteUser(data.user.id); return json({ error: profileError.message }, 400); }
    await admin.from('admin_audit_log').insert({ actor_id: data.user.id, action: 'super_admin_bootstrapped', target_type: 'profile', target_id: data.user.id });
    return json({ success: true, message: 'Administrador principal criado. Remova ou rotacione o segredo de inicialização imediatamente.' });
  } catch (e) { return json({ error: e instanceof Error ? e.message : 'Erro inesperado.' }, 500); }
});
function json(body: unknown, status = 200) { return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }); }

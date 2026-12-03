import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
    const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const authHeader = req.headers.get('Authorization') ?? '';
    const callerClient = createClient(url, anon, { global: { headers: { Authorization: authHeader } } });
    const { data: { user: caller } } = await callerClient.auth.getUser();
    if (!caller) return json({ error: 'Não autenticado.' }, 401);
    const admin = createClient(url, service);
    const { data: actor } = await admin.from('profiles').select('role,active').eq('id', caller.id).maybeSingle();
    if (!actor?.active || !['super_admin','admin'].includes(actor.role)) return json({ error: 'Apenas administradores podem criar contas.' }, 403);

    const body = await req.json();
    const { full_name, ra, email, password, role } = body;
    const allowed = ['admin','student','teacher','instructor','staff'];
    if (!full_name || !ra || !email || !password || !role) return json({ error: 'Preencha nome, identificador institucional, e-mail, senha e categoria.' }, 400);
    if (!allowed.includes(role)) return json({ error: 'Categoria de conta inválida.' }, 400);
    if (String(password).length < 10) return json({ error: 'A senha deve ter pelo menos 10 caracteres.' }, 400);
    const { data: created, error: createError } = await admin.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { full_name } });
    if (createError || !created.user) return json({ error: createError?.message ?? 'Não foi possível criar a conta.' }, 400);
    const { error: profileError } = await admin.from('profiles').insert({ id: created.user.id, full_name, ra: String(ra).trim(), email: String(email).toLowerCase(), role });
    if (profileError) {
      await admin.auth.admin.deleteUser(created.user.id);
      return json({ error: profileError.message }, 400);
    }
    await admin.from('admin_audit_log').insert({ actor_id: caller.id, action: 'account_created', target_type: 'profile', target_id: created.user.id, metadata: { role, ra } });
    return json({ success: true, user_id: created.user.id });
  } catch (e) { return json({ error: e instanceof Error ? e.message : 'Erro inesperado.' }, 500); }
});
function json(body: unknown, status = 200) { return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }); }

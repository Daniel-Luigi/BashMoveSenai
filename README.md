# BashMove SENAI

Marketplace interno para troca de itens, objetos e serviços casuais entre alunos, professores, instrutores e funcionários. Interface React + Vite, banco Supabase (Postgres + Auth + Storage + RLS) e publicação na Vercel.

> A marca SENAI foi aplicada a partir do arquivo de logo fornecido pelo solicitante. Antes de disponibilizar publicamente, confirme a autorização institucional para uso da marca e valide o projeto com a direção/TI e com o responsável por privacidade/LGPD.

## Funcionalidades incluídas

- Login sem cadastro público; contas são provisionadas pela administração.
- Administrador principal inicializado por função segura e segredo de uso único.
- Administradores podem cadastrar alunos, professores, instrutores, funcionários e outros administradores.
- Identificador institucional (RA ou matrícula institucional) obrigatório e único para todas as categorias.
- Marketplace com pesquisa, categorias, anúncios de itens e serviços casuais.
- Inventário pessoal com fotos, descrição e condição dos itens.
- Ofertas, recusa, aceite e contraoferta.
- Transação criada no servidor após aceite; conclusão somente após confirmação dos dois participantes.
- Transferência do item de inventário após conclusão da troca.
- Perfil público com nome, identificador institucional, foto e inventário disponível.
- Histórico pessoal; administradores visualizam todas as transações e podem filtrar por nome, RA e data.
- Denúncias vinculadas a transações, com triagem administrativa e pesquisa por RA/nome/data.
- Tema claro/escuro, layout responsivo e identidade visual SENAI.

## Requisitos

- Node.js 20 ou superior (recomendado).
- Conta Supabase.
- Conta GitHub.
- Conta Vercel.
- Supabase CLI para publicar Edge Functions (opcionalmente via `npx supabase`).

## 1. Executar localmente

No Windows 11, extraia o ZIP, abra a pasta `bashmove-senai` no terminal e rode:

```powershell
npm install
Copy-Item .env.example .env
```

Preencha `.env` com a URL e a chave pública (anon/publishable) do projeto Supabase:

```env
VITE_SUPABASE_URL=https://SEU-PROJETO.supabase.co
VITE_SUPABASE_ANON_KEY=SUA_CHAVE_PUBLICA_ANON
```

Depois:

```powershell
npm run dev
```

O endereço local será exibido pelo Vite (normalmente `http://localhost:5173`). Para gerar a versão de produção:

```powershell
npm run build
```

A pasta publicada será `dist`.

## 2. Criar e configurar o Supabase

1. Crie um projeto no [Supabase](https://supabase.com/).
2. Abra **SQL Editor → New query**.
3. Copie e execute o conteúdo de `supabase/migrations/202612030001_initial_schema.sql`.
4. Em **Project Settings → API**, copie Project URL e a chave pública anon/publishable para o `.env` local e, depois, para as variáveis da Vercel.
5. Confirme em **Storage** que o bucket `marketplace` foi criado. O bucket contém imagens de perfil, inventário e anúncios. O upload só é permitido em pastas com o ID do próprio usuário; a leitura das imagens é pública para que apareçam nos perfis e anúncios.

### Importante sobre a migração

A migração cria tabelas, índices, funções, gatilhos, políticas RLS e bucket de imagens. Execute-a em um projeto Supabase novo. Em uma instalação existente, revise e adapte a migração antes de executar. Não apague tabelas ou dados de produção para aplicar atualizações futuras.

## 3. Publicar as Edge Functions

Instale/execute o Supabase CLI e vincule o projeto:

```powershell
npx supabase login
npx supabase link --project-ref SEU_PROJECT_REF
```

Publique as funções:

```powershell
npx supabase functions deploy admin-create-user
npx supabase functions deploy bootstrap-admin --no-verify-jwt
```

Configure o segredo de bootstrap e a origem da aplicação. Gere um segredo aleatório forte e guarde-o temporariamente:

```powershell
$secret = [Convert]::ToBase64String((1..48 | ForEach-Object { Get-Random -Maximum 256 }))
npx supabase secrets set BOOTSTRAP_SECRET="$secret" APP_ORIGIN="https://SEU-DOMINIO.vercel.app"
```

### Criar o administrador principal (uma única vez)

Substitua URL, chave pública, segredo, nome, RA/matrícula, e-mail e senha. A senha precisa ter pelo menos 12 caracteres.

```powershell
$body = @{
  full_name = "Administrador SENAI"
  ra = "ADMIN-001"
  email = "admin@seudominio.com"
  password = "SENHA-FORTE-DE-12-OU-MAIS-CARACTERES"
} | ConvertTo-Json

Invoke-RestMethod `
  -Method Post `
  -Uri "https://SEU-PROJETO.supabase.co/functions/v1/bootstrap-admin" `
  -Headers @{ apikey = "SUA_CHAVE_PUBLICA_ANON"; "x-bootstrap-secret" = $secret } `
  -ContentType "application/json" `
  -Body $body
```

A função só cria o superadministrador se ainda não existir um. Após a resposta de sucesso, remova imediatamente o segredo de inicialização:

```powershell
npx supabase secrets unset BOOTSTRAP_SECRET
```

Não coloque `service_role`, `BOOTSTRAP_SECRET` ou qualquer segredo administrativo no `.env` do frontend, GitHub ou Vercel. A chave `VITE_SUPABASE_ANON_KEY` é pública e protegida pelas políticas RLS.

## 4. Publicar na Vercel

1. Crie um repositório GitHub e envie todo o conteúdo desta pasta.
2. Na Vercel, escolha **Add New → Project** e importe o repositório.
3. Framework: Vite (detecção automática).
4. Build command: `npm run build`.
5. Output directory: `dist`.
6. Adicione as variáveis de ambiente `VITE_SUPABASE_URL` e `VITE_SUPABASE_ANON_KEY` em **Settings → Environment Variables**.
7. Clique em Deploy.
8. Atualize `APP_ORIGIN` no Supabase para o domínio final da Vercel, caso tenha mudado, e redeploy das funções se necessário.

A cada `git push` na branch conectada, a Vercel fará uma nova publicação.

## 5. Como administrar

- Entre com o e-mail e a senha do administrador principal.
- Abra **Administração → Criar usuário** para provisionar novas contas.
- Use o papel Administrador apenas para pessoas autorizadas.
- Usuários comuns não têm interface nem permissão de banco para criar contas.
- Consulte **Todas as transações** para filtrar por nome/RA e data.
- Consulte as denúncias no painel administrativo; altere o status para aberta, em análise, resolvida ou improcedente.

## Modelo de dados

- `profiles`: identidade, RA/matrícula, papel e foto.
- `inventory_items`: inventário pessoal.
- `listings`: anúncios publicados.
- `offers`: propostas e contraofertas.
- `transactions`: trocas aceitas e confirmações bilaterais.
- `reports`: denúncias e análise administrativa.
- `admin_audit_log`: trilha de auditoria de operações administrativas.

## Segurança e privacidade

- O frontend não possui chave `service_role`.
- Criação de usuários e bootstrap usam Edge Functions com chave de serviço no servidor.
- O bootstrap é protegido por segredo, só pode ser usado uma vez e deve ser desativado após a inicialização.
- RLS está habilitado nas tabelas principais.
- Usuários não podem alterar seu RA, e-mail ou papel pela tela de perfil.
- O e-mail não é disponibilizado nos perfis públicos; nome, RA/matrícula, categoria, foto e bio são exibidos a usuários autenticados conforme a proposta.
- Aceite e conclusão de troca são operações transacionais no banco; a conclusão exige confirmação das duas partes.
- Faça backups regulares no Supabase e teste restauração antes de atualizações relevantes.

## Pontos para validação antes de uso institucional

Este repositório entrega uma base funcional de produto, mas não substitui homologação da instituição. Antes de abrir para alunos e funcionários, configure política de privacidade/termos, canal de suporte, regras de serviços permitidos, retenção de denúncias e procedimento de suspensão. Confirme também com a instituição se RA/matrícula pode aparecer em perfis visíveis aos demais usuários. Para uma implantação de produção, recomendo adicionar recuperação de senha por fluxo institucional, verificação de domínio de e-mail, limites de upload, monitoramento, backup automatizado e revisão independente das políticas RLS.

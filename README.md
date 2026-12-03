# BashMove SENAI — versão estática (sem Node.js)

Aplicação web estática em **HTML + CSS + JavaScript**, com Supabase para autenticação, banco de dados e armazenamento. A publicação segue o mesmo padrão do Ganbaru: GitHub + Vercel, sem `npm install`, sem build local e sem Node.js.

## Estrutura

```text
BashMove-SENAI/
├── index.html
├── config.js
├── manifest.webmanifest
├── sw.js
├── logo.webp
├── icon-192.png
├── icon-512.png
├── apple-touch-icon.png
└── supabase/
    ├── schema.sql
    └── functions/
        ├── _shared/cors.ts
        ├── bootstrap-admin/index.ts
        └── admin-create-user/index.ts
```

## 1. Criar o projeto Supabase

1. Entre em https://supabase.com/dashboard e crie um projeto chamado `BashMove SENAI`.
2. Escolha a região mais próxima disponível (São Paulo, se disponível).
3. Crie e guarde a senha do banco.
4. Abra **SQL Editor > New query**.
5. Abra `supabase/schema.sql`, copie todo o conteúdo e cole no SQL Editor.
6. Clique em **Run**. Use um projeto novo para esta primeira instalação.
7. Em **Project Settings > API Keys** (ou Connect), copie:
   - Project URL
   - Publishable key (ou chave pública `anon`, se o painel apresentar esse nome)

### Configurar `config.js`

Abra `config.js` e substitua os dois valores de exemplo:

```js
window.BASHMOVE_CONFIG = {
  url: 'https://SEU-PROJETO.supabase.co',
  anonKey: 'SUA_CHAVE_PUBLICA'
};
```

Use somente a Publishable/anon key. **Nunca** use `service_role` ou Secret key nesse arquivo.

### Configurar autenticação

Em **Authentication > Providers > Email**, mantenha Email habilitado.

Em **Authentication > Settings** (a localização exata pode variar), desative o cadastro público/anonymous sign-ups, se a opção estiver disponível. O BashMove não oferece botão de cadastro: as contas devem ser criadas pela função administrativa. A criação via Admin API continua funcionando mesmo com cadastro público desativado.

Em **Authentication > URL Configuration**, configure depois da publicação:
- Site URL: `https://SEU-APP.vercel.app`
- Redirect URLs: `https://SEU-APP.vercel.app/**`

## 2. Criar o administrador principal

A conta principal é criada uma única vez por uma Edge Function protegida por um segredo temporário. Não existe senha de administrador gravada no código do site.

### 2.1 Instalar Supabase CLI (não requer Node.js)

Baixe o executável oficial para Windows na documentação:
https://supabase.com/docs/guides/cli

Instale o binário seguindo as instruções para Windows e abra um novo PowerShell. Os comandos abaixo usam `supabase` diretamente; não usam `npx` nem Node.js.

### 2.2 Conectar o CLI

No PowerShell, entre na pasta do projeto (a pasta que contém `index.html`) e execute:

```powershell
supabase login
supabase link --project-ref SEU_PROJECT_REF
```

O Project Ref é o trecho da URL do painel:
`supabase.com/dashboard/project/SEU_PROJECT_REF`

### 2.3 Publicar as funções

```powershell
supabase functions deploy admin-create-user
supabase functions deploy bootstrap-admin --no-verify-jwt
```

### 2.4 Definir a origem e o segredo de inicialização

Use a URL provisória da Vercel depois que ela existir. Antes disso, para teste inicial, a origem CORS pode permanecer `*`; defina a URL de produção ao final.

Gere um segredo aleatório no PowerShell:

```powershell
$bytes = New-Object byte[] 48
[System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
$secret = [Convert]::ToBase64String($bytes)
supabase secrets set BOOTSTRAP_SECRET="$secret"
```

### 2.5 Criar a conta principal

Edite os valores abaixo e execute no mesmo PowerShell, onde `$secret` ainda está definido:

```powershell
$body = @{
  full_name = "Administrador SENAI"
  ra = "ADMIN-001"
  email = "SEU-EMAIL"
  password = "SENHA-FORTE-COM-12-CARACTERES-OU-MAIS"
} | ConvertTo-Json

Invoke-RestMethod `
  -Method Post `
  -Uri "https://SEU_PROJECT_REF.supabase.co/functions/v1/bootstrap-admin" `
  -Headers @{
    apikey = "SUA_PUBLISHABLE_KEY"
    "x-bootstrap-secret" = $secret
  } `
  -ContentType "application/json" `
  -Body $body
```

A URL do projeto é `https://SEU_PROJECT_REF.supabase.co` (substitua pelo Project Ref real). Use seu e-mail e uma senha forte. A função exige senha com pelo menos 12 caracteres.

Depois que a resposta indicar sucesso, remova o segredo imediatamente:

```powershell
supabase secrets unset BOOTSTRAP_SECRET
```

A função também impede a criação de um segundo administrador principal. Guarde as credenciais da conta em um gerenciador de senhas.

## 3. Publicar no GitHub

1. Entre em https://github.com e crie um repositório, por exemplo `bashmove-senai`.
2. Deixe o repositório privado enquanto estiver em desenvolvimento.
3. Envie **todos os arquivos e pastas** desta pasta para a raiz do repositório. A raiz do repositório deve conter `index.html`, `config.js`, `manifest.webmanifest`, `sw.js` e a pasta `supabase`.
4. Não envie segredos temporários, senhas, `service_role` ou arquivos de credenciais. `config.js` contém somente URL e chave pública, mas você pode manter o repositório privado durante o desenvolvimento.

É possível enviar pelo site do GitHub usando **Add file > Upload files**, ou pelo GitHub Desktop. Não é necessário instalar Node.js.

## 4. Publicar na Vercel

1. Entre em https://vercel.com e faça login com GitHub.
2. Clique em **Add New > Project**.
3. Importe o repositório `bashmove-senai`.
4. Configure:
   - Framework Preset: **Other**
   - Root Directory: `./`
   - Build Command: **deixe vazio**
   - Output Directory: `.`
   - Install Command: **deixe vazio**
5. Clique em **Deploy**.

A Vercel vai hospedar os arquivos estáticos e fornecer um endereço `*.vercel.app`. Não há etapa de build.

## 5. Finalizar URLs e CORS

Depois de receber o domínio da Vercel:

1. No Supabase, abra **Authentication > URL Configuration**.
2. Defina Site URL para o endereço real da Vercel.
3. Adicione o domínio em Redirect URLs, por exemplo `https://bashmove-senai.vercel.app/**`.
4. No PowerShell, configure a origem para as Edge Functions:

```powershell
supabase secrets set APP_ORIGIN="https://SEU-APP.vercel.app"
```

5. Reimplante as duas funções para carregar a configuração de CORS:

```powershell
supabase functions deploy admin-create-user
supabase functions deploy bootstrap-admin --no-verify-jwt
```

## 6. Criar usuários

Entre no BashMove com a conta principal. Abra **Administração > Criar usuário**.

O administrador informa:
- Nome completo
- RA/matrícula institucional única
- E-mail
- Senha inicial (mínimo de 10 caracteres)
- Categoria: aluno, professor, instrutor, funcionário ou administrador

Usuários comuns não possuem cadastro público. O perfil/RA é criado pelo backend administrativo.

## 7. Testes antes de divulgar

- Entrar com o administrador principal.
- Criar um usuário de teste de cada categoria.
- Confirmar que o usuário comum não vê a aba Administração.
- Adicionar item ao inventário e publicar anúncio.
- Entrar com uma segunda conta e enviar oferta.
- Testar aceitar, recusar e contraofertar.
- Confirmar a transação nas duas contas; ela só deve ser concluída após ambas confirmarem.
- Enviar denúncia e verificar no painel administrativo.
- Testar tema claro/escuro e navegação no celular.

## 8. Atualizar o site

Edite os arquivos, envie um commit para a branch principal do GitHub e a Vercel fará novo deploy automaticamente. Alterações em `schema.sql` não são aplicadas automaticamente: qualquer alteração futura de banco deve ser preparada como migração SQL incremental, com backup antes.

## Observações importantes para produção

- A Publishable/anon key no `config.js` é pública por definição; a proteção dos dados depende das políticas RLS do banco.
- Nunca exponha `service_role`, Secret key ou `BOOTSTRAP_SECRET` no navegador/GitHub.
- A primeira versão mantém o armazenamento de imagens no bucket `marketplace` privado, com links assinados temporários.
- A interface exibe o RA nos perfis, conforme o requisito inicial. Antes de liberar a plataforma, confirme com a instituição se essa exposição é autorizada e adequada à LGPD.
- O projeto é uma primeira versão funcional para homologação. Antes do uso institucional amplo, faça revisão de segurança das políticas RLS, regras de moderação, limites de upload, retenção de dados, backups e fluxo de disputas.
- A troca fica concluída somente depois que os dois participantes confirmam a entrega.

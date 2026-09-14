# API do Starchats

Referência completa das APIs do Starchats: as quatro superfícies que existem, como cada uma
autentica, e o que muda em relação ao Chatwoot original.

Tudo aqui foi verificado no código desta branch (`release/v2.6.0-star`). Onde algo difere do
upstream, está marcado. O caminho do arquivo está citado sempre que uma afirmação depende dele,
para você conferir quando o código mudar.

> Existe um OpenAPI em `swagger/`, servido em `/swagger` e `/doc`. Ele é herdado do upstream e
> **não cobre as rotas exclusivas deste fork** (protocolos, fluxos de conversa, Evolution, Cosmos,
> companies). Use-o como ponto de partida, não como verdade.

---

## As quatro APIs

| API | Prefixo | Autenticação | Para quê |
|---|---|---|---|
| **Aplicação** | `/api/v1/accounts/:account_id/...` | `api_access_token` (usuário ou bot) ou cookie de sessão | O grosso do produto: conversas, contatos, caixas de entrada, relatórios |
| **Plataforma** | `/platform/api/v1/...` | `api_access_token` de um **Platform App** | Criar/gerenciar contas e usuários de fora. Só super admin cria o app |
| **Pública (Canal API)** | `/public/api/v1/inboxes/:identifier/...` | Nenhuma — o identificador da caixa é a credencial | Construir seu próprio canal de mensagens |
| **Widget** | `/api/v1/widget/...` | `website_token` + JWT em `X-Auth-Token` | Consumida pelo widget de chat; não é feita para integração direta |

Há ainda `/api/v2/accounts/:account_id/reports/...` — só relatórios, mesma autenticação da API de
aplicação.

---

## 1. Autenticação

Este é o ponto que mais confunde, porque **o Starchats usa três mecanismos diferentes** e os nomes
se parecem.

### 1.1 `api_access_token` — o token que você usa para integrar

É o token de longa duração. **Não é JWT** — é um token opaco aleatório (`has_secure_token`)
guardado na tabela `access_tokens`, associado polimorficamente a um `User` ou a um `AgentBot`
(`app/models/access_token.rb`).

```http
GET /api/v1/accounts/1/conversations HTTP/1.1
api_access_token: SEU_TOKEN_AQUI
```

O header é exatamente `api_access_token` (o Rails também aceita `HTTP_API_ACCESS_TOKEN`).
Não use `Authorization: Bearer` — não funciona.

**Onde obter o seu:** Perfil › Configurações do perfil, campo *Token de acesso*. Pela API, ele vem
no payload do login (veja 1.2) e pode ser rotacionado com:

```http
POST /api/v1/profile/reset_access_token
```

Rotacionar invalida o token anterior imediatamente (`profiles_controller.rb:65`).

**Como o servidor decide:** `app/controllers/api/base_controller.rb` verifica se o header
`api_access_token` está presente. Se estiver, autentica por token; se não, cai para sessão de
usuário. Ou seja, **o mesmo endpoint aceita as duas formas** — o dashboard usa sessão, sua
integração usa token.

Um detalhe que costuma passar batido: o token do usuário carrega **todas as permissões daquele
usuário**, em **todas as contas** de que ele participa. Não existe escopo por conta nem por
recurso. Se você precisa de acesso restrito, crie um usuário dedicado com função personalizada.

### 1.2 Login por e-mail e senha — e o JWT do MFA

O login é `POST /auth/sign_in` (devise_token_auth):

```json
{ "email": "agente@empresa.com.br", "password": "..." }
```

**Resposta sem MFA — HTTP 200.** O corpo traz o usuário, incluindo `access_token` (o token da
seção 1.1). Os headers trazem o par de sessão do devise_token_auth:

```
access-token: <token de sessão>
client:       <id do dispositivo>
uid:          <e-mail>
expiry:       <timestamp>
```

> ⚠️ **`access-token` (header, com hífen) e `access_token` (corpo, com underline) são coisas
> diferentes.** O primeiro é a sessão do dashboard, expira em 2 meses e é rotativa por dispositivo.
> O segundo é o token de API permanente. Para integração, use o do corpo.

Configuração em `config/initializers/devise_token_auth.rb`:

| Opção | Valor | Efeito |
|---|---|---|
| `token_lifespan` | 2 meses | Validade do token de sessão |
| `change_headers_on_each_request` | `false` | O token de sessão **não** rotaciona a cada request |
| `max_number_of_devices` | 25 | Sessões simultâneas por usuário |
| `remove_tokens_after_password_reset` | `true` | Trocar a senha derruba todas as sessões |

**Resposta com MFA — HTTP 206 Partial Content.** Aqui entra o único JWT do fluxo de login:

```json
{ "mfa_required": true, "mfa_token": "eyJhbGciOiJIUzI1NiJ9..." }
```

Esse `mfa_token` é um **JWT HS256 assinado com o `secret_key_base` da aplicação**, com payload
`{ user_id, exp }` e **validade de 5 minutos** (`app/services/mfa/token_service.rb`). Ele não
autentica nada sozinho — serve só para amarrar a segunda etapa à primeira.

Segunda etapa, no mesmo endpoint:

```json
{ "mfa_token": "eyJ...", "otp_code": "123456" }
```

ou, se o usuário perdeu o autenticador:

```json
{ "mfa_token": "eyJ...", "backup_code": "abcd-efgh" }
```

Aí sim vem o 200 com os headers de sessão e o corpo completo.
Implementação em `app/controllers/devise_overrides/sessions_controller.rb`.

**Limite de sessões.** Ao atingir 25 sessões ativas, um cliente que não seja navegador recebe a
sessão mais antiga despejada automaticamente; o dashboard recebe **HTTP 409** com a lista de
sessões para o usuário escolher qual encerrar. Se você escrever um cliente próprio, trate o 409.

### 1.3 Onde mais aparece JWT

Além do MFA, o `JWT` é usado em lugares que **não** são autenticação de API:

| Uso | Arquivo | O que é |
|---|---|---|
| Sessão do widget | `app/services/widget/token_service.rb` | JWT HS256, payload `{source_id, inbox_id, exp, iat}`, validade padrão **180 dias** (configurável em `WIDGET_TOKEN_EXPIRY`) |
| OAuth de integrações | `app/helpers/{shopify,linear,notion,instagram,tiktok}/integration_helper.rb` | JWT de estado (`state`) no fluxo OAuth, assinado com o *client secret* da integração |

Todos herdam de `app/services/base_token_service.rb`: **HS256**, chave =
`Rails.application.secret_key_base`. Consequência operacional: **trocar o `SECRET_KEY_BASE`
invalida todos os widgets abertos e todos os fluxos de MFA e OAuth em andamento.**

### 1.4 Tokens de bot

Um Agent Bot também tem `access_token` e usa o mesmo header. A diferença é que **bots só alcançam
uma lista fixa de endpoints**, definida em `app/controllers/concerns/access_token_auth_helper.rb`:

| Controller | Ações liberadas |
|---|---|
| `conversations` | `show`, `toggle_status`, `toggle_typing_status`, `toggle_priority`, `create`, `update`, `custom_attributes` |
| `conversations/messages` | `create` |
| `conversations/assignments` | `create` |
| `conversations/labels` | `index`, `create` |

Qualquer outra rota devolve **401** com `"Access to this endpoint is not authorized for bots"`.
O token do bot aparece na resposta de `GET /api/v1/accounts/:id/agent_bots` **apenas para
administradores**.

### 1.5 API de Plataforma

Autentica com o `api_access_token` de um **Platform App**, não de um usuário
(`app/controllers/platform_controller.rb`). Duas particularidades:

1. O Platform App só pode tocar recursos que estejam na sua lista de permissíveis
   (`platform_app_permissibles`). Fora dela: **401 `"Non permissible resource"`**.
2. Um recurso criado pelo app entra nessa lista automaticamente. Recursos criados por fora, não.

Só o super admin cria um Platform App (`/super_admin/platform_apps`).

### 1.6 API Pública (Canal API) — sem autenticação

`/public/api/v1/inboxes/:inbox_identifier/...` **não tem autenticação**. O `inbox_identifier` é a
credencial: quem tem o identificador pode criar contatos, conversas e mensagens naquela caixa de
entrada. Trate-o como segredo.

Há uma camada opcional de integridade: o **HMAC de identidade**. Se a caixa tiver
`hmac_mandatory`, o contato precisa vir com `identifier_hash`, que é:

```
HMAC-SHA256(hmac_token_da_caixa, identifier)
```

em hexadecimal. A comparação é `secure_compare`, resistente a *timing attack*
(`app/controllers/api/v1/widget/contacts_controller.rb:75`). Sem isso, qualquer um que conheça o
identificador pode se passar por um contato existente.

---

## 2. Habilitação da API por conta

`Api::V1::Accounts::BaseController` chama `validate_token_api_access`, que consulta
`Current.account.api_and_webhooks_enabled?`. Se der falso, **403** com
`"API access is not enabled for this account"`.

**Neste fork, esse método retorna `true` incondicionalmente** (`app/models/account.rb:191`) — era
um gate de plano no upstream e billing foi removido daqui. Não documente para o cliente como algo
que ele possa configurar; hoje é sempre ligado.

Há um efeito colateral em `app/views/api/v1/models/_user.json.jbuilder:7`: o campo `access_token`
só vem preenchido se **alguma** conta do usuário tiver API habilitada. Como é sempre `true`, vem
sempre preenchido.

---

## 3. API de Aplicação — mapa de recursos

Todos sob `/api/v1/accounts/:account_id`. São 60+ grupos de recurso; o que segue é o mapa por área,
com os exclusivos do fork marcados com ★.

**Conversas e mensagens**
`conversations` (+ `messages`, `assignments`, `labels`, `participants`, `direct_uploads`,
`custom_attributes`, `transcript`) · `bulk_actions` · `calls` ★ · `whatsapp_calls` ★

**Contatos e empresas**
`contacts` (+ `conversations`, `contact_inboxes`, `labels`, `notes`) · `companies` ★ (com
`contacts`, `conversations`, `notes`) · `contact_inboxes` · `data_imports`

**Caixas de entrada e canais**
`inboxes` · `inbox_members` · `channels/evolution_channel` ★ · `whatsapp` ·
`callbacks` · `google` / `microsoft` (OAuth de e-mail)

**Atendimento**
`agents` · `teams` · `assignable_agents` · `custom_roles` · `agent_capacity_policies` ·
`assignment_policies` · `canned_responses` · `macros` · `labels` ·
`custom_attribute_definitions` · `custom_filters`

**Automação e SLA**
`automation_rules` · `sla_policies` · `applied_slas` · `conversation_flows` ★ ·
`protocol_policies` ★ · `protocols` ★ (com `protocol_comments`)

**Cosmos (IA)** ★ — o namespace inteiro é renomeado neste fork (upstream: `captain`)
`cosmos/assistants` (+ `scenarios`, `inboxes`, `guardrails`, `response_guidelines`) ·
`cosmos/documents` · `cosmos/assistant_responses` · `cosmos/faq_suggestions` ·
`cosmos/custom_tools` · `cosmos/copilot_threads` (+ `copilot_messages`) · `cosmos/agent_sessions` ·
`cosmos/bulk_actions` · `cosmos/message_reports`

**Relatórios** — em `/api/v2/`
`reports` · `reports/summary` · `reports/drilldown` · `csat_survey_responses` · `reporting_events`

**Campanhas e central de ajuda**
`campaigns` (+ `campaign_contacts`) · `portals` (+ `categories`, `articles`)

**Integrações e administração**
`integrations/apps` · `integrations/hooks` · `webhooks` · `dashboard_apps` · `agent_bots` ·
`audit_logs` · `saml_settings` · `notification_settings` · `notifications` · `upload` ·
`branded_email_layout` · `onboarding` ★

Para a assinatura exata de cada rota (verbo, path, parâmetros), a fonte da verdade é:

```bash
bundle exec rails routes | grep 'api/v1/accounts'
```

---

## 4. Webhooks de saída

Configuráveis em Configurações › Integrações › Webhooks, ou via
`POST /api/v1/accounts/:account_id/webhooks`.

**Eventos disponíveis** (`app/models/webhook.rb:32`) — a lista é fechada; enviar um evento fora
dela é erro de validação:

```
conversation_created      conversation_updated       conversation_status_changed
conversation_typing_on    conversation_typing_off    conversation_sla_breached
message_created           message_updated
contact_created           contact_updated
inbox_created             inbox_updated
webwidget_triggered
```

### Assinatura HMAC — verifique sempre

Se o webhook tiver segredo configurado, cada entrega leva três headers
(`lib/webhooks/trigger.rb:53`):

| Header | Conteúdo |
|---|---|
| `X-Starchats-Delivery` | Id único da entrega — use para idempotência |
| `X-Starchats-Timestamp` | Unix timestamp da assinatura |
| `X-Starchats-Signature` | `sha256=<hex>` |

A assinatura é calculada sobre **`timestamp` + `.` + `corpo cru`**:

```
X-Starchats-Signature = "sha256=" + HMAC_SHA256(segredo, timestamp + "." + body)
```

Exemplo de verificação em Ruby:

```ruby
def webhook_valido?(request, segredo)
  ts   = request.headers['X-Starchats-Timestamp']
  sig  = request.headers['X-Starchats-Signature']
  body = request.raw_post

  return false if ts.blank? || sig.blank?
  return false if (Time.now.to_i - ts.to_i).abs > 300 # rejeita replay antigo

  esperado = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', segredo, "#{ts}.#{body}")}"
  ActiveSupport::SecurityUtils.secure_compare(sig, esperado)
end
```

Use o corpo **cru**, antes de qualquer parse — reserializar o JSON muda os bytes e quebra a
assinatura. Compare com `secure_compare`, não com `==`.

> **Atenção ao nome do header.** No upstream é `X-Chatwoot-*`; aqui é `X-Starchats-*`. Quem
> migrar de uma instalação Chatwoot precisa ajustar o receptor.

**Entrega e retentativa:** as requisições saem por `SafeFetch` (ssrf_filter), então **URLs que
resolvem para rede privada são bloqueadas**, inclusive via redirecionamento — isso pega quem tenta
apontar o webhook para `localhost` ou para um IP interno. Falhas retentam 3 vezes com 3 segundos
de espera.

### Webhook de Agent Bot

Mesmo mecanismo e mesmos headers. O segredo fica no bot, e a interface oferece regenerar
(*"Use o segredo abaixo para verificar as assinaturas do webhook"*). Regenerar invalida o anterior
na hora.

---

## 5. Limites de requisição (rate limit)

`config/initializers/rack_attack.rb`. Estoura → **HTTP 429**. Quase todos os limites são
ajustáveis por variável de ambiente, então confirme os valores da sua instalação.

**Global**

| Regra | Limite padrão | Janela | Env |
|---|---|---|---|
| Por IP, tudo | 3000 | 1 min | `RACK_ATTACK_LIMIT` |

**Autenticação** (fixos, não configuráveis)

| Regra | Limite | Janela |
|---|---|---|
| Login por IP | 5 | 5 min |
| Login por e-mail | 10 | 15 min |
| Verificação de MFA por IP | 5 | 1 min |
| Login MFA por IP / por token | 10 | 1 min |
| Reset de senha por IP | 5 | 30 min |
| Reset de senha por e-mail | 5 | 1 h |
| Reenvio de confirmação | 5 | 30 min (IP) / 1 h (e-mail) |
| Criação de conta por IP | 5 | 30 min |
| Login de super admin | 5 | 5 min (IP) / 15 min (e-mail) |

**API de aplicação**

| Rota | Limite | Janela | Env |
|---|---|---|---|
| `POST /upload` | 60 | 1 h | — |
| `GET /contacts/search` | 100 | 1 min | `RATE_LIMIT_CONTACT_SEARCH` |
| `conversations/:id/transcript` | 1000 | 1 h | `RATE_LIMIT_CONVERSATION_TRANSCRIPT` |
| `DELETE /conversations/:id` | 60 | 1 min | `RATE_LIMIT_CONVERSATION_DELETE` |
| `POST /agents` | 100 | 1 dia | `RATE_LIMIT_AGENT_CREATE` |
| `DELETE /agents/:id` | 50 | 1 dia | `RATE_LIMIT_AGENT_DELETE` |
| `conversations/meta` | 30 | 1 min | `RATE_LIMIT_CONVERSATIONS_META` |
| `/api/v2/.../reports` (conta) | 1000 | 1 min | `RATE_LIMIT_REPORTS_API_ACCOUNT_LEVEL` |
| `/api/v2/.../reports` (usuário) | 100 | 1 min | `RATE_LIMIT_REPORTS_API_USER_LEVEL` |
| `/api/v2/.../reports/drilldown` | — | 1 min | `RATE_LIMIT_REPORTS_DRILLDOWN_API_USER_LEVEL` |

**Widget** — o bloco inteiro pode ser desligado com `ENABLE_RACK_ATTACK_WIDGET_API=false`

| Rota | Limite | Janela | Chave do balde |
|---|---|---|---|
| `POST /widget/conversations` | 30 | 1 min | IP + `website_token` |
| `POST /widget/messages` | 60 | 1 min | IP + `website_token` |
| `PATCH /widget/contact` | 60 | 1 h | IP |
| `GET /widget` (carga inicial) | 200 | 1 h | IP |
| `POST /widget/conversations/transcript` | 5 | 1 h | IP |

Os dois primeiros são chaveados por **IP + token do site**, de propósito: widgets atrás de um NAT
compartilhado (uma empresa inteira saindo por um IP) não competem pelo mesmo balde.

IPs confiáveis (`allowed_ip?`) e o endpoint de health check ficam fora de qualquer contagem.

---

## 6. Convenções de resposta

- Formato: JSON. Todas as rotas de API têm `defaults: { format: 'json' }`.
- Erros de autenticação: **401** com `{ "error": "..." }`.
- API desabilitada para a conta: **403**.
- Permissão negada (Pundit): **403**.
- Registro inexistente: **404**.
- Validação: **422** com os erros do modelo.
- Rate limit: **429**.
- MFA pendente: **206**.
- Limite de sessões atingido (navegador): **409**.

Paginação: a maioria dos índices aceita `page`, mas **o tamanho da página varia por recurso** —
não assuma um número único:

| Recurso | Itens por página |
|---|---|
| Conversas | 25 (`CONVERSATION_RESULTS_PER_PAGE`) |
| Contatos | 15 |
| Anexos de uma conversa | 100 |

Conversas e contatos devolvem a contagem em metadados; confira o jbuilder do recurso, porque o
formato varia entre `meta` e headers.

---

## 7. Exemplos completos

### Listar conversas abertas

```bash
curl -sS 'https://SEU_DOMINIO/api/v1/accounts/1/conversations?status=open' \
  -H 'api_access_token: SEU_TOKEN'
```

### Enviar mensagem numa conversa

```bash
curl -sS -X POST 'https://SEU_DOMINIO/api/v1/accounts/1/conversations/42/messages' \
  -H 'api_access_token: SEU_TOKEN' \
  -H 'Content-Type: application/json' \
  -d '{"content":"Olá! Como posso ajudar?","message_type":"outgoing","private":false}'
```

`private: true` cria nota interna, invisível para o contato.

### Criar contato e conversa pelo Canal API (sem token)

```bash
# 1. contato
curl -sS -X POST 'https://SEU_DOMINIO/public/api/v1/inboxes/IDENTIFICADOR/contacts' \
  -H 'Content-Type: application/json' \
  -d '{"identifier":"cliente-123","name":"Maria","email":"maria@exemplo.com.br"}'
# devolve source_id

# 2. conversa
curl -sS -X POST 'https://SEU_DOMINIO/public/api/v1/inboxes/IDENTIFICADOR/contacts/SOURCE_ID/conversations' \
  -H 'Content-Type: application/json'

# 3. mensagem
curl -sS -X POST 'https://SEU_DOMINIO/public/api/v1/inboxes/IDENTIFICADOR/contacts/SOURCE_ID/conversations/ID/messages' \
  -H 'Content-Type: application/json' \
  -d '{"content":"Preciso de ajuda"}'
```

### Login com MFA, do início ao fim

```bash
# 1. credenciais -> 206
curl -sS -i -X POST 'https://SEU_DOMINIO/auth/sign_in' \
  -H 'Content-Type: application/json' \
  -d '{"email":"agente@empresa.com.br","password":"senha"}'
# { "mfa_required": true, "mfa_token": "eyJ..." }

# 2. codigo do autenticador -> 200 + headers de sessao
curl -sS -i -X POST 'https://SEU_DOMINIO/auth/sign_in' \
  -H 'Content-Type: application/json' \
  -d '{"mfa_token":"eyJ...","otp_code":"123456"}'
```

O `mfa_token` vale 5 minutos. Passou disso, recomece do passo 1.

---

## 8. Diferenças em relação ao Chatwoot

Se alguém for adaptar uma integração existente de Chatwoot para o Starchats:

| O que muda | Detalhe |
|---|---|
| Headers de webhook | `X-Chatwoot-*` → **`X-Starchats-*`** |
| Namespace de IA | `/captain/...` → **`/cosmos/...`**, e os campos `captain_*` viraram `cosmos_*` |
| Gate de API por plano | `api_and_webhooks_enabled?` é sempre `true`; não há plano para checar |
| Rotas de billing | **Removidas.** `/api/v1/accounts/:id/{checkout,subscription,limits,...}` não existem |
| Recursos novos | `companies`, `protocols`, `protocol_policies`, `conversation_flows`, `calls`, `whatsapp_calls`, `channels/evolution_channel` |
| Telemetria | Removida. Nenhuma chamada sai para `hub.2.chatwoot.com` |

---

## 9. Segurança — o que dizer ao cliente

- O `api_access_token` **não tem escopo**: vale para todas as contas do usuário e para tudo que
  ele pode fazer. Para integração, crie um usuário dedicado com função personalizada restrita,
  em vez de usar o token de um administrador.
- O `inbox_identifier` do Canal API **é** a credencial. Vazou, qualquer um escreve na sua caixa
  de entrada. Ligue o HMAC de identidade quando os contatos forem usuários autenticados do
  seu sistema.
- Verifique a assinatura de todo webhook recebido. Sem isso, qualquer um que descubra sua URL
  injeta eventos falsos.
- Rotacionar o `SECRET_KEY_BASE` invalida sessões de widget, tokens de MFA em andamento e estados
  de OAuth. Planeje a troca.
- Trocar a senha de um usuário derruba todas as sessões dele (`remove_tokens_after_password_reset`),
  mas **não** invalida o `api_access_token`. Para isso, use
  `POST /api/v1/profile/reset_access_token`.

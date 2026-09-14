# Documentação do Starchats

Fonte única para escrever a documentação oficial em `starchats.com.br`. Duas partes:

1. **[Referência da API](#parte-1--referência-da-api)** — as quatro APIs, os três mecanismos de
   autenticação, webhooks e limites de requisição. É material pronto para virar página.
2. **[Páginas de ajuda que o produto espera](#parte-2--páginas-de-ajuda-que-o-produto-espera)** —
   as 31 URLs que o aplicativo já aponta para fora e que hoje dão 404, com o que cada página
   precisa responder.

Tudo foi verificado contra o código da branch `release/v2.6.0-star`. Os caminhos de arquivo estão
citados para você reconferir quando o código mudar.

---

## Parte 1 — Referência da API

Referência completa das APIs do Starchats: as quatro superfícies que existem, como cada uma
autentica, e o que muda em relação ao Chatwoot original.

Tudo aqui foi verificado no código desta branch (`release/v2.6.0-star`). Onde algo difere do
upstream, está marcado. O caminho do arquivo está citado sempre que uma afirmação depende dele,
para você conferir quando o código mudar.

> Existe um OpenAPI em `swagger/`, servido em `/swagger` e `/doc`. Ele é herdado do upstream e
> **não cobre as rotas exclusivas deste fork** (protocolos, fluxos de conversa, Evolution, Cosmos,
> companies). Use-o como ponto de partida, não como verdade.

---

### As quatro APIs

| API | Prefixo | Autenticação | Para quê |
|---|---|---|---|
| **Aplicação** | `/api/v1/accounts/:account_id/...` | `api_access_token` (usuário ou bot) ou cookie de sessão | O grosso do produto: conversas, contatos, caixas de entrada, relatórios |
| **Plataforma** | `/platform/api/v1/...` | `api_access_token` de um **Platform App** | Criar/gerenciar contas e usuários de fora. Só super admin cria o app |
| **Pública (Canal API)** | `/public/api/v1/inboxes/:identifier/...` | Nenhuma — o identificador da caixa é a credencial | Construir seu próprio canal de mensagens |
| **Widget** | `/api/v1/widget/...` | `website_token` + JWT em `X-Auth-Token` | Consumida pelo widget de chat; não é feita para integração direta |

Há ainda `/api/v2/accounts/:account_id/reports/...` — só relatórios, mesma autenticação da API de
aplicação.

---

### 1. Autenticação

Este é o ponto que mais confunde, porque **o Starchats usa três mecanismos diferentes** e os nomes
se parecem.

#### 1.1 `api_access_token` — o token que você usa para integrar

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

#### 1.2 Login por e-mail e senha — e o JWT do MFA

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

#### 1.3 Onde mais aparece JWT

Além do MFA, o `JWT` é usado em lugares que **não** são autenticação de API:

| Uso | Arquivo | O que é |
|---|---|---|
| Sessão do widget | `app/services/widget/token_service.rb` | JWT HS256, payload `{source_id, inbox_id, exp, iat}`, validade padrão **180 dias** (configurável em `WIDGET_TOKEN_EXPIRY`) |
| OAuth de integrações | `app/helpers/{shopify,linear,notion,instagram,tiktok}/integration_helper.rb` | JWT de estado (`state`) no fluxo OAuth, assinado com o *client secret* da integração |

Todos herdam de `app/services/base_token_service.rb`: **HS256**, chave =
`Rails.application.secret_key_base`. Consequência operacional: **trocar o `SECRET_KEY_BASE`
invalida todos os widgets abertos e todos os fluxos de MFA e OAuth em andamento.**

#### 1.4 Tokens de bot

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

#### 1.5 API de Plataforma

Autentica com o `api_access_token` de um **Platform App**, não de um usuário
(`app/controllers/platform_controller.rb`). Duas particularidades:

1. O Platform App só pode tocar recursos que estejam na sua lista de permissíveis
   (`platform_app_permissibles`). Fora dela: **401 `"Non permissible resource"`**.
2. Um recurso criado pelo app entra nessa lista automaticamente. Recursos criados por fora, não.

Só o super admin cria um Platform App (`/super_admin/platform_apps`).

#### 1.6 API Pública (Canal API) — sem autenticação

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

### 2. Habilitação da API por conta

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

### 3. API de Aplicação — mapa de recursos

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

### 4. Webhooks de saída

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

#### Assinatura HMAC — verifique sempre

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

#### Webhook de Agent Bot

Mesmo mecanismo e mesmos headers. O segredo fica no bot, e a interface oferece regenerar
(*"Use o segredo abaixo para verificar as assinaturas do webhook"*). Regenerar invalida o anterior
na hora.

---

### 5. Limites de requisição (rate limit)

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

### 6. Convenções de resposta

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

### 7. Exemplos completos

#### Listar conversas abertas

```bash
curl -sS 'https://SEU_DOMINIO/api/v1/accounts/1/conversations?status=open' \
  -H 'api_access_token: SEU_TOKEN'
```

#### Enviar mensagem numa conversa

```bash
curl -sS -X POST 'https://SEU_DOMINIO/api/v1/accounts/1/conversations/42/messages' \
  -H 'api_access_token: SEU_TOKEN' \
  -H 'Content-Type: application/json' \
  -d '{"content":"Olá! Como posso ajudar?","message_type":"outgoing","private":false}'
```

`private: true` cria nota interna, invisível para o contato.

#### Criar contato e conversa pelo Canal API (sem token)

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

#### Login com MFA, do início ao fim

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

### 8. Diferenças em relação ao Chatwoot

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

### 9. Segurança — o que dizer ao cliente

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

---

## Parte 2 — Páginas de ajuda que o produto espera

Este arquivo lista **todas as URLs de documentação que o Starchats aponta para fora do
aplicativo**. Elas apontam para `https://starchats.com.br/...` desde o commit `0904ce6e57`, que
substituiu o domínio de encurtador do upstream (`chwt.app`). **Nenhuma dessas páginas existe
ainda** — hoje o cliente que clica em qualquer uma delas cai num 404 do site oficial.

São 31 URLs distintas. 15 estão acessíveis na interface agora; 5 existem no código mas nenhuma
tela as alcança; 2 precisam de uma decisão de endereço antes de virarem página; 2 são de billing
(removido deste fork); e 7 são de superfícies específicas (Cosmos, WhatsApp, infraestrutura).

---

### Como os links são montados

Existem dois mecanismos, e eles **se sobrepõem parcialmente**:

**1. `app/javascript/dashboard/helper/featureHelper.js`** — um mapa `FEATURE_HELP_URLS` de
`chave → URL`. É lido por `getHelpUrlForFeature()` em apenas dois lugares:

- `routes/dashboard/settings/components/BaseSettingsHeader.vue` — o cabeçalho de todas as telas de
  configuração. Cada tela passa `feature-name="<chave>"`; se a chave existir no mapa, aparece um
  link de ajuda no topo. Se não existir, **nenhum link é renderizado** (silenciosamente).
- `components-next/cosmos/pageComponents/overview/QuickLinks.vue` — o card "docs" da aba Visão
  geral do Cosmos.

**2. `config/features.yml`** — cada feature pode ter um `help_url`. O helper
`ApplicationHelper#feature_help_urls` lê esse arquivo e injeta o resultado em
`window.chatwootConfig.helpUrls` (em `app/views/layouts/vueapp.html.erb:43`).

> ⚠️ **`helpUrls` não é lido por nenhum JavaScript.** Confirmei com grep: zero consumidores.
> As 12 `help_url` do `features.yml` são, hoje, peso morto — todas duplicam URLs que o
> `featureHelper.js` já serve. Mantenha as duas em sincronia mesmo assim, porque um merge futuro
> do upstream pode passar a consumir esse canal.

Uma observação que muda o escopo: `app/javascript/shared/store/globalConfig.js:61` define
`isOnStarchatsCloud: () => true` (fixo neste fork). Ou seja, **as superfícies "só na nuvem"
estão todas visíveis**, incluindo o card de docs do Cosmos. Não dá para assumir que algum
desses links está escondido.

---

### Prioridade 1 — links vivos na interface (15)

Estes aparecem para o usuário hoje. Cada um é o link de ajuda no topo da tela de configuração
correspondente, exceto o último.

| Slug | Tela onde aparece | `feature-name` |
|---|---|---|
| `/hc/inboxes` | Configurações › Caixas de entrada | `inboxes` |
| `/hc/agents` | Configurações › Agentes | `agents` |
| `/hc/teams` | Configurações › Times | `team_management` |
| `/hc/labels` | Configurações › Etiquetas | `labels` |
| `/hc/canned` | Configurações › Respostas rápidas *e* Funções personalizadas | `canned_responses` |
| `/hc/custom-attributes` | Configurações › Atributos personalizados | `custom_attributes` |
| `/hc/macros` | Configurações › Macros | `macros` |
| `/hc/sla` | Configurações › SLA | `sla` |
| `/hc/audit-logs` | Configurações › Logs de auditoria | `audit_logs` |
| `/hc/agent-bots` | Configurações › Bots | `agent_bots` |
| `/hc/integrations` | Configurações › Integrações (índice) | `integrations` |
| `/hc/dashboard-apps` | Configurações › Integrações › Dashboard Apps | `dashboard_apps` |
| `/hc/webhooks` | Configurações › Integrações › Webhooks | `webhook` |
| `/hc/saml` | Configurações › Segurança | `saml` |
| `/cosmos-docs` | Cosmos › Visão geral, card "docs" | `cosmos` |

#### O que cada página precisa entregar

**`/hc/inboxes` — Caixas de entrada**
Quem chega aqui está criando ou configurando um canal. Cubra: o que é uma caixa de entrada e como
ela se relaciona com conversas e contatos; a lista de canais suportados **neste fork**
(WhatsApp Cloud API oficial, Evolution via QR Code, YCloud, Twilio, 360Dialog, Website/widget,
E-mail via IMAP/SMTP ou OAuth Google/Microsoft, Telegram, Facebook, Instagram, SMS, Line, API);
membros da caixa de entrada vs. agentes da conta; horário comercial; atribuição automática;
política de inatividade. **Não** documente canais que o fork não tem.

**`/hc/agents` — Agentes**
Convite, papéis (administrador, agente), disponibilidade (online/ocupado/invisível), o que
acontece com as conversas de um agente removido, e limites de capacidade. Vale um bloco sobre
funções personalizadas, já que elas compartilham a tela.

**`/hc/teams` — Times**
Diferença entre time e caixa de entrada (é a dúvida número um). Como atribuir conversa a um time,
notificações de time, e como time interage com atribuição automática e SLA.

**`/hc/labels` — Etiquetas**
Criar, cor, aplicar manualmente e via automação/macro, filtrar por etiqueta, e como etiquetas
aparecem em relatórios. Mencione que etiqueta é por conta, não por caixa de entrada.

**`/hc/canned` — Respostas rápidas**
Criar, atalho com `/`, variáveis disponíveis (`{{contact.name}}` etc.), e onde elas aparecem no
editor. Esta URL também é servida na tela de **Funções personalizadas** — provavelmente um
descuido do upstream; considere criar `/hc/custom-roles` e corrigir o `feature-name` da tela
`settings/customRoles/Index.vue`, que hoje passa `canned_responses`.

**`/hc/custom-attributes` — Atributos personalizados**
Atributos de contato vs. de conversa; os tipos (texto, número, link, lista, caixa de seleção,
data); o campo **padrão regex** e a **dica do regex** (exclusivos deste fork); como usar em
filtros, automações e no público do assistente Cosmos.

**`/hc/macros` — Macros**
O que uma macro pode fazer (alterar status, atribuir, etiquetar, enviar mensagem, resolver),
execução manual vs. via automação, e escopo (pessoal vs. da conta).

**`/hc/sla` — SLA**
As três métricas e suas siglas na interface: **FRT** (primeira resposta), **NRT** (próxima
resposta), **RT** (resolução). Como criar uma política, aplicar a caixas de entrada, o que conta
como violação, e quem é alertado. A tela vazia usa "Enterprise P0/P1" como exemplo de política —
use os mesmos exemplos na doc para o usuário reconhecer.

**`/hc/audit-logs` — Logs de auditoria**
Quais eventos são registrados (login/logout, agentes, times, membros de caixa de entrada,
configurações da conta, caixas de entrada, webhooks, regras de automação, macros, exclusão de
conversas), por quanto tempo ficam, e como filtrar por período e por pessoa.

**`/hc/agent-bots` — Bots**
Criar um bot, a URL de webhook, o **segredo de webhook** e como verificar a assinatura, o formato
do payload, e como o bot passa a conversa para um humano. Público é desenvolvedor — inclua
exemplo de requisição e resposta.

**`/hc/integrations` — Integrações (visão geral)**
Índice das integrações disponíveis neste fork: Slack, Linear, Notion, Shopify, Dialogflow,
webhooks, Dashboard Apps. Uma linha por integração com link para a página específica.

**`/hc/dashboard-apps` — Dashboard Apps**
O que é (iframe embutido na barra lateral da conversa), o contrato de dados que o Starchats envia
para o iframe via `postMessage`, e um exemplo mínimo funcional. Público é desenvolvedor.

**`/hc/webhooks` — Webhooks**
A lista de eventos assináveis, o formato do payload por evento, política de retentativa, e como
validar a origem. Inclua o evento `conversation_sla_breached`, que é recente.

**`/hc/saml` — SAML SSO**
Passo a passo com os campos exatos da tela: **ACS URL**, **SSO URL**, **SP Entity ID**,
**IdP Entity ID**, certificado. Exemplos para os IdPs comuns (Okta, Azure AD, Google Workspace),
e o que acontece com usuários que já existiam por senha.

**`/cosmos-docs` — Cosmos (hub)**
Esta é a porta de entrada do produto de IA e a mais visível: fica na aba **Visão geral** do
Cosmos, num card com ícone de livro. Precisa ser um índice, não um artigo: o que é o Cosmos,
assistentes, documentos (base de conhecimento), FAQs, cenários, diretrizes de resposta, limites
de atuação, ferramentas personalizadas, playground, e como ler as métricas da própria tela de
visão geral (tempo economizado, resoluções que permaneceram fechadas, tempo mediano de resolução,
motivos de transferência, CSAT do Cosmos).

---

### Prioridade 2 — Cosmos, nas telas vazias (4)

Aparecem como botão "Saiba mais" nos *feature spotlights* e estados vazios do Cosmos. Quem vê
está prestes a configurar a funcionalidade pela primeira vez — o texto precisa ser prático, não
conceitual.

| Slug | Onde aparece |
|---|---|
| `/cosmos-assistant` | Cosmos › Assistentes (estado vazio, em dois componentes) |
| `/cosmos-document` | Cosmos › Documentos (estado vazio) |
| `/cosmos-faq` | Cosmos › FAQs (índice e aba Pendentes) |
| `/hc/cosmos-tools` | Cosmos › Ferramentas personalizadas (estado vazio) |

**`/cosmos-assistant` — Assistentes**
Criar um assistente, conectá-lo a caixas de entrada, e as configurações que a tela oferece:
**público** (todos vs. condições sobre atributos do contato/conversa), **agenda** (sempre,
dentro ou fora do horário comercial), **temperatura das respostas**, e sobretudo
**o que fazer quando o cliente para de responder** — os três modos são "aguardar o cliente",
"sempre resolver" e "deixar o Cosmos avaliar" (recomendado). Explique a diferença, porque é a
decisão que mais gera dúvida.

**`/cosmos-document` — Documentos**
As duas origens (URL de página web e arquivo PDF, máximo 10 MB), como funciona a atualização
automática e manual, o que cada status de sincronização significa (atualizado, atualizando,
atualização travada, falhou, ainda não atualizado) e o que fazer em cada erro (página não
encontrada, acesso negado, tempo esgotado, conteúdo vazio).

**`/cosmos-faq` — FAQs**
De onde vêm as sugestões de FAQ, o fluxo de aprovação (pendente → aprovada), aprovação em lote,
e como uma FAQ aprovada muda as respostas do assistente. A aba Pendentes tem seu próprio banner
com contador — a doc deve explicar por que revisar importa.

**`/hc/cosmos-tools` — Ferramentas personalizadas**
Público é desenvolvedor. Cubra: definir a ferramenta (nome, descrição, endpoint), os tipos de
autenticação suportados (**Bearer Token** e **Basic Auth**), os tipos de parâmetro
(String, Boolean, Array, Object), e como o assistente decide chamar a ferramenta. Documente o
comportamento de rede: as requisições passam por `SafeFetch` (ssrf_filter), então **endereços
privados e redirecionamentos para rede interna são bloqueados** — isso vai gerar chamado de
suporte se não estiver escrito.

---

### Prioridade 3 — WhatsApp e infraestrutura (3)

| Slug | Onde aparece | Público |
|---|---|---|
| `/migrate-whatsapp` | Configurações › Caixa de entrada › banner e diálogo de migração manual | Administrador |
| `/dev/ms` | Super Admin › Configurações, descrição do campo Azure App ID | Quem instala |
| `/v4/migration` | Mensagem de erro do migrate e do script de deploy | Quem opera o servidor |

**`/migrate-whatsapp` — Migração manual do WhatsApp**
Como migrar uma caixa de entrada do Evolution/WhatsApp Web para a plataforma oficial
(Meta Cloud API) sem perder conversas, contatos e mensagens. Liste as permissões necessárias no
app da Meta — a interface cita `whatsapp_business_messaging` e `whatsapp_business_management`.
Explique o estado "migração concluída, mas o canal precisa ser reautorizado", que a interface
mostra e o usuário não vai entender sozinho.

**`/dev/ms` — Configurar o Azure para e-mail Microsoft**
Registrar o app no Azure AD, permissões de Microsoft Graph, URL de redirecionamento, e onde colar
o App ID e o segredo no Super Admin. É pré-requisito da caixa de entrada de e-mail Microsoft.

**`/v4/migration` — Extensão `vector` do PostgreSQL**
Aparece em dois lugares, sempre como falha: na migration `20250104200055_create_cosmos_tables.rb`
quando `CREATE EXTENSION vector` falha, e no `deployment/setup_20.04.sh`. A página precisa dizer
como instalar o **pgvector** na distribuição em uso e como conceder a permissão que o
`CREATE EXTENSION` exige (normalmente superusuário). Sem essa página, quem sobe o Starchats do
zero trava aqui.

---

### Precisam de uma decisão antes de virar página (2)

Estas duas eram links encurtados opacos do upstream. Eu troquei só o domínio, então o caminho
**não significa nada** em `starchats.com.br` e não deve ser publicado como está:

| Slug atual | Onde está | O que fazer |
|---|---|---|
| `/zM7G2yU` | `WhatsappBusinessManagementToken.vue:18` | Escolher um slug real, ex.: `/hc/whatsapp-business-management-token`, e atualizar a constante |
| `/g2-review` | `CampaignEmptyStateContent.js:117` | Texto de **exemplo** de campanha, sugerindo ao cliente avaliar o produto no G2. Ou aponte para sua página de avaliação, ou reescreva o exemplo para algo que faça sentido no seu mercado |

O conteúdo de `/zM7G2yU` deve ser: onde obter o **token de gerenciamento do WhatsApp Business**
no Meta Business Manager, quais permissões ele precisa, e por que o Starchats pede (sincronizar
modelos e ler a saúde da conta).

---

### Existem no código mas nenhuma tela alcança (5)

Verifiquei todos os consumidores de `getHelpUrlForFeature`: nenhuma tela passa estes
`feature-name`. As URLs estão no mapa, mas não há como o usuário clicar nelas hoje.
**Baixa prioridade**, a menos que você queira adicionar o link de ajuda nessas telas.

| Slug | Chave | Tela que *deveria* usar |
|---|---|---|
| `/hc/campaigns` | `campaigns` | Campanhas |
| `/hc/reports` | `reports` | Relatórios |
| `/hc/help-center` | `help_center` | Central de ajuda / Portais |
| `/hc/email` | `channel_email` | Novo canal de e-mail |
| `/hc/fb` | `channel_facebook` | Novo canal de Facebook |

Se quiser ativá-las, basta passar `feature-name="campaigns"` (etc.) no `BaseSettingsHeader` da
tela correspondente — o link aparece sozinho.

---

### Billing — não escreva estas (2)

| Slug | Chave | Situação |
|---|---|---|
| `/pricing` | `billing` | Billing foi removido deste fork |
| `/hc/cosmos_billing` | `cosmos_billing` | idem |

As chaves continuam no `featureHelper.js`, mas são inertes: o mapa só é lido por chave, e nenhuma
tela de billing existe. Não gastem tempo com essas páginas.

---

### Telas sem link de ajuda nenhum

Estas telas passam um `feature-name` que **não existe** no mapa, então o cabeçalho não mostra
link. Se você quiser documentação para elas, precisa criar a página **e** adicionar a chave em
`featureHelper.js`:

`linear_integration` · `notion_integration` · `slack_integration` · `shopify_integration` ·
`automation` · `conversation-workflow` · `protocol-policies` · `assignment-policy`

Somam-se a essas as telas de *hooks* de integração (`IntegrationHooks.vue` e
`MultipleIntegrationHooks.vue`), que passam `:feature-name="integrationId"` — um valor dinâmico
que nunca vai coincidir com uma chave do mapa. Se quiser link de ajuda ali, o mapa precisa
receber uma chave por id de integração.

Das oito, três são funcionalidades exclusivas deste fork e não têm equivalente no upstream —
vale documentar com prioridade:

- **`protocol-policies`** — Protocolos de atendimento (numeração tipo SAC, com prefixo configurável)
- **`assignment-policy`** — Políticas de atribuição, incluindo o modo **distribuição igualitária**
  com janela de tempo e limite de desequilíbrio
- **`conversation-workflow`** — Atributos obrigatórios de conversa

E, fora do `BaseSettingsHeader`, também são exclusivos do fork e não têm doc nenhuma:
**Fluxos de conversa** (reengajamento + resolução automática + etiquetas duplas),
**Antispam por caixa de entrada**, e o canal **Evolution** (QR Code).

---

### Manutenção

O upstream reintroduz `chwt.app` toda vez que toca um desses arquivos. Depois de cada port:

```bash
grep -rn 'chwt\.app' --exclude-dir=node_modules --exclude-dir=.git .
```

e reescreva o domínio. A única ocorrência que deve **permanecer** como `chwt.app` é
`lib/tasks/asset_clean.rake:1`, que é a citação do artigo de onde aquela task foi copiada —
trocar o domínio ali criaria uma atribuição falsa.

O procedimento completo está em `PROCEDURE.md`, seção "Help links point at starchats.com.br".

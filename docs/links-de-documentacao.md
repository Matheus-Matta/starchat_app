# Documentação externa referenciada pelo produto

Este arquivo lista **todas as URLs de documentação que o Starchats aponta para fora do
aplicativo**. Elas apontam para `https://starchats.com.br/...` desde o commit `0904ce6e57`, que
substituiu o domínio de encurtador do upstream (`chwt.app`). **Nenhuma dessas páginas existe
ainda** — hoje o cliente que clica em qualquer uma delas cai num 404 do site oficial.

São 31 URLs distintas. 15 estão acessíveis na interface agora; 5 existem no código mas nenhuma
tela as alcança; 2 precisam de uma decisão de endereço antes de virarem página; 2 são de billing
(removido deste fork); e 7 são de superfícies específicas (Cosmos, WhatsApp, infraestrutura).

---

## Como os links são montados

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

## Prioridade 1 — links vivos na interface (15)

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

### O que cada página precisa entregar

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

## Prioridade 2 — Cosmos, nas telas vazias (4)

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

## Prioridade 3 — WhatsApp e infraestrutura (3)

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

## Precisam de uma decisão antes de virar página (2)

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

## Existem no código mas nenhuma tela alcança (5)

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

## Billing — não escreva estas (2)

| Slug | Chave | Situação |
|---|---|---|
| `/pricing` | `billing` | Billing foi removido deste fork |
| `/hc/cosmos_billing` | `cosmos_billing` | idem |

As chaves continuam no `featureHelper.js`, mas são inertes: o mapa só é lido por chave, e nenhuma
tela de billing existe. Não gastem tempo com essas páginas.

---

## Telas sem link de ajuda nenhum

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

## Manutenção

O upstream reintroduz `chwt.app` toda vez que toca um desses arquivos. Depois de cada port:

```bash
grep -rn 'chwt\.app' --exclude-dir=node_modules --exclude-dir=.git .
```

e reescreva o domínio. A única ocorrência que deve **permanecer** como `chwt.app` é
`lib/tasks/asset_clean.rake:1`, que é a citação do artigo de onde aquela task foi copiada —
trocar o domínio ali criaria uma atribuição falsa.

O procedimento completo está em `PROCEDURE.md`, seção "Help links point at starchats.com.br".

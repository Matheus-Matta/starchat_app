# Porting upstream Chatwoot v4.14.1 -> v4.16.2 into starchats

Branch `release/v2.5.1-star`. Upstream remote: `upstream` (github.com/chatwoot/chatwoot).

> This file lives in the repo on purpose. The first copy was written to the session
> scratchpad and was wiped when the session ended, taking the translation script and the
> rspec logs with it.

## Running the suites

```
# backend -- BOTH overrides are required, see below
POSTGRES_DATABASE=chatwoot_test VITE_RUBY_SKIP_COMPATIBILITY_CHECK=true \
  RAILS_ENV=test bundle exec rspec

# frontend
pnpm test
```

**`POSTGRES_DATABASE=chatwoot_test`** — `.env` sets `POSTGRES_DATABASE=chatwoot_dev`, and
`config/database.yml` resolves the test database as `ENV.fetch('POSTGRES_DATABASE',
'chatwoot_test')`, so test and development both point at `chatwoot_dev`.
`rails db:test:prepare` would drop and recreate the developer's database. Rails'
EnvironmentMismatchError is the only guard — **never** run the `db:environment:set` command
its error message suggests. Proposed fix (CI does not set the variable, so it is safe):

```yaml
test:
  database: "<%= ENV.fetch('POSTGRES_TEST_DATABASE', 'chatwoot_test') %>"
```

**`VITE_RUBY_SKIP_COMPATIBILITY_CHECK=true`** — `vite_ruby` is 3.10.2 (what upstream v4.16.2
wants) but `package.json` is frozen at `vite-plugin-ruby ^5.0.0`, and Rails refuses to boot
on the mismatch. Upstream pairs 3.10.2 with `^5.2.1`. Bumping package.json is the real fix
and is a justified exception to the frontend freeze: it is a build-tool version coupled to a
backend gem, not UI code.

## Porting method

Upstream code is translated on the way in:

| upstream | here |
|---|---|
| `enterprise/` path segment | `starchat/` |
| `captain` path segment / identifier | `cosmos` (case-preserving) |
| `lib/captain/`, `spec/lib/captain/` | `starchat/lib/cosmos/`, `spec/starchat/lib/cosmos/` |
| `Enterprise::` namespace | `Starchat::` |

`Enterprise::` is anchored on `::` and on `mod_with('...')` so `StarchatsApp.enterprise?` and
`StarchatAccountsController`, which this fork keeps, are left alone.

Build a `xlat` branch holding one commit per upstream tag (each tag's tree with the
translation applied), then **cherry-pick** — never merge. Cherry-pick uses the commit's
parent as the merge base, so only that tag's delta lands. Merging drags the whole
translation in; it produced 436 spurious conflicts when tried.

Per tag:

```
FREEZE="app/javascript public tests theme LICENSE vite.config.ts vite.shared.ts \
        vite.lib.config.ts vitest.config.ts tailwind.config.js package.json pnpm-lock.yaml"
git cherry-pick -n <xlat-sha>
for p in $FREEZE; do git checkout HEAD -- "$p" 2>/dev/null; done
git diff --cached --name-only --diff-filter=A -- $FREEZE | xargs -r git rm -qf --
for f in $(git diff --name-only --diff-filter=U -- app/javascript public tests theme); do
  git rm -qf -- "$f"; done          # new upstream frontend files have no HEAD version
git diff --name-only --diff-filter=U   # resolve what is left
```

`DU` conflicts are files this fork deleted (mostly Captain v1 task services, replaced by the
v2 agent architecture) — keep them deleted.

**Never resolve `Gemfile.lock` by side.** Taking upstream's dropped this fork's `bunny` and
`caxlsx`. Run `bundle lock`, then `bundle check`.

Before committing: `ruby -c` every changed `.rb`, confirm
`git diff --cached --name-only -- app/javascript LICENSE` is empty, grep for leftover
`<<<<<<<`, and run `rails zeitwerk:check`. Zeitwerk is what catches namespace mistakes —
development lazy-loads and hides them, production eager-loads and fails to boot.

## Status

- [x] v4.14.2 — `eb100ed468` (+ lockfile fix `fc910a53e1`)
- [x] v4.15.0 — `af8d53d167`
- [x] v4.15.1 — `447c76539e` (upstream revert of the unread-count filters)
- [x] autoload fix — `2460aaa9a2`
- [ ] v4.16.0 — measured: 463 conflicts, **93 after the freeze** (54 UU, 38 DU, 1 AA)
      * re-lands the unread-count filters v4.15.1 reverted, redesigned around
        `FilteredCountStore` / `FilteredCountInvalidator` and the `unread_count_for_filters`
        flag. Take it this time; it is not the reverted `UserFilterNotifier`.
      * the `channel/whatsapp.rb` conflict adds `after_create :sync_templates`, which this
        fork already declares (with a rubocop disable). Do not end up with it twice.
      * `campaign.rb` auto-merges and keeps our `draft: 2, processing: 3` enum.
- [ ] v4.16.1 (31 overlapping files)
- [ ] v4.16.2 (52) + bump `config/app.yml` to 4.16.2
- [ ] reconcile `featurable.rb`, review the 23 new migrations
- [ ] run rspec green, then the full suite
- [ ] blanket `chatwoot` -> `starchats` rename (excluding `@chatwoot/*` npm packages,
      `github.com/chatwoot/*` URLs). Renames the widget SDK events too, which breaks
      customer integrations listening for `chatwoot:ready` — they must be told first.
- [ ] frontend/dashboard port, including removing the now-unreachable billing UI

## v4.17.0 / v4.17.1 port

Done on branch `port-v417`, merged into `release/v2.5.1-star`. `config/app.yml` and
`VERSION_CW` are at 4.17.1.

The `xlat` branch could not be reused: it stops at v4.16.2 and predates the blanket
`chatwoot` -> `starchats` rename, so its delta would have re-introduced the old names in
every touched hunk. A second chain, `xlat2`, was built with the rename folded into the
translation, which keeps the cherry-picks readable:

| upstream | here |
|---|---|
| `enterprise/` path segment | `starchat/` |
| `captain` anywhere in a path or identifier | `cosmos` (case preserving) |
| `chatwoot` anywhere | `starchats` (case preserving) |
| `Enterprise::` | `Starchat::` |

`@chatwoot/*` npm packages, `github.com/chatwoot/*` URLs and the `chatwoot_dev` /
`chatwoot_test` / `chatwoot_production` database names are excluded from the rename.
The script is `xlat.py`; it reproduces the existing `xlat` tip for v4.16.2 byte for byte
when the chatwoot rule is switched off, which is how it was validated.

The freeze list grew: v4.17 adds `vite.widget.analyze.config.mts`, `vite.sdk.analyze.config.mts`,
`vitest.config.ts` and `vitest.i18n.js`. Check for new root-level `vite*` / `vitest*` files
on every future tag — they arrive with no HEAD version to restore, so they slip past
`git checkout HEAD --`.

Measured: v4.17.0 was 833 conflicts, **72 after the freeze**; v4.17.1 was 7.

Schema regeneration: `db:schema:load` marks every migration older than the schema version
as already applied, and four of v4.17.0's migrations are dated before this fork's schema
version. Delete those rows from `schema_migrations` before `db:migrate`, or they are
silently skipped and the next migration fails on a missing table. Real databases are not
affected — they run them out of order as usual.

## v4.17 decisions that must not be undone

- Rails stays at `~> 7.1`. Upstream pinned 7.2.3.1 and swapped `azure-storage-blob` for
  `azure-blob`, bumped `administrate-field-belongs_to_search` and `sidekiq`; all of that is
  a divergent change to existing dependencies, so the current pins were kept. Two pieces of
  incoming code assumed 7.2 and were adapted: `Avatar::AvatarFromUrlJob` lost
  `self.enqueue_after_transaction_commit = true` (no such setting before 7.2; the job keeps
  7.1's enqueue timing), and `Llm::SpeechToTextService` was reparented from the
  `Llm::LegacyBaseOpenAiService` this fork deleted onto `Llm::BaseOpenAiService`.
- `speedshop-cloudwatch` was accepted, because `config/initializers/sidekiq.rb` merged
  upstream's CloudWatch block. It is `require: false` and off unless
  `ENABLE_SIDEKIQ_CLOUDWATCH` is set.
- The SLA and custom-roles controllers did **not** take upstream's
  `ensure_*_feature_enabled` gates. Both flags default to `enabled: false` and the service
  that used to switch them on per plan was removed from this fork, so the gate would have
  locked working accounts out.
- `Conversations::PermissionFilterService` keeps this fork's inbox/team/assignee scope, so
  upstream's `plan_hint_selective_filter` planner hint (and the `inbox_id + 0` query it
  needs) was left out along with the two call sites that passed it.
- `Cosmos::InboxPendingConversationsResolutionJob` keeps this fork's simple time-based
  `perform`. Upstream's rewrite routes through `Cosmos::ConversationCompletionService`,
  which this fork does not carry, and `cosmos_tasks` is enabled by default here, so the
  rewrite would have raised on the default path. The scheduler job above it *did* take the
  new `assistant.inactive_conversation_resolution_disabled?` check, so an assistant set to
  `auto_resolve_mode: 'disabled'` is never enqueued.
- Audio transcription keeps this fork's provider dispatcher (openai / whisper); upstream's
  `Llm::SpeechToTextService` rewrite of it was not taken, though the service itself landed
  for voice-call recordings.
- `Starchat::MessageTemplates::HookExecutionService` keeps this fork's version: upstream's
  depends on `message.cosmos_response_triggering?` from the `Starchat::Message` module this
  fork does not have.
- `AutoAssignment::AgentAssignmentService` took upstream's `assign_under_lock` design,
  because `AutoAssignmentHandler` now calls it from the conversation's `before_save`. This
  fork's audit log moved into `assign_under_lock`, so both paths still write it and a failed
  save rolls the audit row back with it.
- `Cosmos::Assistant::AgentRunnerService` took upstream's version wholesale. The fork's copy
  called a `format_response` that exists nowhere, and the response builder job now depends on
  `response_discarded?` / `handoff_completed?` / `responding_to_message_id:`.
- `Starchat::Conversation` gained `attr_accessor :cosmos_activity_reason,
  :cosmos_activity_reason_type`. `with_cosmos_activity_context` has been calling those
  accessors without them being defined anywhere.
- Session audit rows keep this fork's `logout_reason` shape rather than upstream's
  `insert_all!` rewrite, and Cosmos response usage still counts off cloud.

## What only the suite caught

Run the suites from a worktree and `public/vite-test` will be missing: `config/vite.json`
points test at that directory with `autoBuild: false`, so every request that renders a
layout 500s on "Vite Ruby can't find entrypoints/...". `spec/controllers/dashboard_controller_spec.rb`
does not fail on that, it *hangs*: Rails 7.1 renders the error page through
`ActionView::Template::Handlers::ERB#find_offset`, which spins on that template. Copy
`public/vite-test` from a built checkout before running rspec (it is gitignored).

- Rails 7.2 commits a transaction block that is exited with `return`; 7.1 with
  `load_defaults 7.0` rolls it back. Upstream writes `return` inside `with_lock` freely, so
  grep incoming code for it — `Cosmos::Copilot::ReplySuggestionService` was writing every
  discarded and failed suggestion and then throwing it away. `next` is the fix.
- `HTTParty::Response#dig` only works when the body actually parses as JSON; a stub with no
  `Content-Type` silently yields a String. The v4.17.0 template sync reads its pagination
  cursor with `dig`, which broke the Evolution migration specs that stubbed the old
  `?access_token=` URL.
- Upstream enterprise modules can depend on OSS methods this fork replaced.
  `Starchat::Whatsapp::OneoffCampaignService` calls `extract_audience_labels`, which does
  not exist here (this fork's audience is contact-based), and it raised on every WhatsApp
  campaign. Prepended modules fail at call time, not at boot, so `zeitwerk:check` says
  nothing — only the suite finds them.

## The frontend port (v4.14.1 -> v4.17.1)

The backend port froze `app/javascript`; this one lands it. The frontend was three
tags behind the backend, so the delta is taken straight from `xlat2(v4.14.1)` to
`xlat2(v4.17.1)`: build both endpoints with the same translation, `git commit-tree` a
synthetic commit carrying the later tree on the earlier parent, then cherry-pick that
and restore every non-frontend path from HEAD. 686 conflicts, of which:

- **570** non-English locale files: resolved to upstream's, per the AGENTS rule that
  Crowdin owns them.
- **12** `locale/en/*.json`: merged key by key with `script/port/json3way.py` — upstream's
  new keys come in, this fork's edits and deletions win. Verify afterwards that no key the
  fork's code still calls was dropped: `SLASH_COMMANDS.IMAGE` had been deleted here, and
  the v4.17 editor calls it again.
- **28** favicons/app icons: this fork deleted them for `public/brand-assets/`; kept deleted.
- the rest by hand.

Watch for these, all of which the suite caught after the merge looked clean:

- Resolving a conflict by keeping *both* sides duplicates whatever each side declared in
  full — props, imports, methods, whole `computed` blocks. Ten files parsed only after
  deduplication. `npx eslint <changed files>` and grepping for `Parsing error` finds them
  in one pass.
- Upstream components reach for things this fork removed: `Paywall.vue`, `UpgradePage`,
  and five references to the `billing_settings_index` route that no longer exists. A
  `router.push` to a missing route throws at runtime, so every reference has to go, not
  just the import.
- Fixtures translated on the way in break expectations computed from their content: the
  SDK cookie hash had to be recomputed once `images.chatwoot.com` became `images.starchats.com`.
- Specs that came with rejected features (the whole `Dashboard.spec.js`, the paywall blocks
  of `commandbar.spec.js` and `useGoToCommandHotKeys.spec.js`) are deleted, not repaired.

`filterHelpers.compareDates` is the one place this port took upstream's behaviour over the
fork's: the fork compared raw timestamps while `filter_service.rb` casts both sides with
`::date`, so the list and the API disagreed on date filters. Upstream's whole-UTC-day
comparison keeps the fork's date-only parsing fix and matches the backend.

## Known, pre-existing, not touched by this port

- `bundle exec rubocop` cannot start: `.rubocop.yml` configures `Starchats/AttachmentDownload`
  and `Style/OneClassPerFile` but its `require:` block is commented out. Pass
  `-r ./rubocop/attachment_download.rb -r ./rubocop/one_class_per_file.rb` to run it.
- `.env.example` carries a stray `=======` line from an earlier merge.
- `Whatsapp::Providers::WhatsappCloudService` defines `csat_template_service` twice.

## Conflict decisions that must not be undone

- `Campaign#campaign_status`: upstream added `processing: 2`, but 2 already means `draft`
  in stored rows. `draft` stays at 2 and `processing` is mapped to 3.
- Campaigns mark `completed!` after processing, not before, now that upstream's
  `mark_processing!` row lock guards re-entry.
- Campaign audience stays contact-based (ours); upstream is still label-based.
- Facebook send service keeps hardcoded `MESSAGE_TAG`/`ACCOUNT_UPDATE`, so upstream's
  `merge_human_agent_tag` and its specs are left out. Meta restricts ACCOUNT_UPDATE to
  account notifications; `HUMAN_AGENT` is the supported tag for agent replies outside the
  24h window. Worth revisiting.
- Cosmos HTTP tool routes through `SafeFetch` (ssrf_filter), replacing a hand-rolled
  `check_private_ip!` that missed DNS rebinding and redirect bypasses.
- `filter_service.rb` stays at this fork's version; upstream's lt/gt refactor buys nothing
  here yet and this fork has a custom-attribute subsystem upstream lacks.
- `db/schema.rb` was hand-merged: our version (higher) plus the union of foreign keys. It
  loads, but regenerate it from migrations against a clean database before deploying.

## Help links point at starchats.com.br

Every `chwt.app` short link upstream ships (help-centre URLs in `config/features.yml` and
`app/javascript/dashboard/helper/featureHelper.js`, the Cosmos empty-state `learn-more-url`s,
the WhatsApp migration/token guides, the pgvector and Azure setup notes) was rewritten to
`https://starchats.com.br/<same path>`. Upstream reintroduces `chwt.app` on every touched
file, so re-run `grep -rn 'chwt\.app'` after each port and rewrite the domain again.

Two of those paths are opaque upstream short links whose targets do not exist under this
domain and need real URLs before they are useful: `/zM7G2yU` (WhatsApp business management
token guide) and `/g2-review` (sample campaign copy). `/pricing` and the two `billing` keys in
`featureHelper.js` are dead — billing is removed from this fork — but the map is only ever
read by key, so they are inert.

`lib/tasks/asset_clean.rake:1` is the one deliberate exception: it cites the upstream article
the task was copied from, so it keeps the original `chwt.app` URL.

## The i18n sweep left three kinds of residue

The `chatwoot` -> `starchats` rename only rewrote Latin-script occurrences, so a full audit of
`app/javascript/{dashboard,widget,survey}/i18n` and `config/locales` turned up:

- **Transliterated brand names the sweep could not see.** `Чатвут` (ru), `צ'אטווט` (he),
  `czatwootem` (pl), `Chatwood` (nl, lt), `Chatwot` (fi), `چت ووت` (fa), `சாட்வூட்` (ta),
  `ചാറ്റ് വൂട്ട്` (ml), `聊天室` used as the brand (zh, zh_CN), plus a leaked third-party brand
  (`Wiseteam`, pt). All rewritten to the Latin `Starchats`, keeping the case suffix where the
  language attaches one (`Starchats-உடன்`, `Starchats-ന്റെ`). Re-grep for these after each port.
- **`Starchat` singular vs `Starchats`.** 141 occurrences across 58 locales; `en` itself has 51
  `Starchats` against 2 singular, so the plural is canonical. Normalised with a
  `Starchat(?![A-Za-z])` boundary, which deliberately spares the `{latestStarchatVersion}`
  interpolation name.
- **`SLA.LIST.EMPTY.TITLE_1` / `TITLE_2` were a false positive of the enterprise rename.**
  Upstream ships `Enterprise P0` / `Enterprise P1` as example SLA policy names for
  enterprise-tier *customers*; `7dd6e24e73` turned them into `Starchat P0`, leaving `DESC_1`
  right below still reading "Issues raised by enterprise customers". Restored in all 49 locales
  that carried the renamed value. Any future `enterprise` sweep must skip this key.

Separately, the upstream `en` pluralisation of `PAGINATION_FOOTER.SHOWING`,
`PAGINATION_FOOTER.CURRENT_PAGE_INFO` and `CONTACTS_LAYOUT.PAGINATION_FOOTER.SHOWING` was lost in
conflict resolution while four locales kept both arms and `COMPANIES_LAYOUT.PAGINATION_FOOTER.SHOWING`
in `en` kept its own -- the two-arm form is restored.

**pt_BR is complete.** It was 926 strings short of `en` (`inboxMgmt` 205, `integrations` 175,
`settings` 95, `mfa` 76 of 95, `cosmos` 45 of 59), all falling back to English at runtime. Every
one is now translated. The 209 values that still read the same as `en` are deliberate -- brand and
product names, protocol names (IMAP, SMTP, STARTTLS), words Portuguese borrows unchanged (Status,
Slug, Portal, Endpoint, Link, Feedback, Interface, Script, Macros), sample placeholders, and format
strings like `( Total )` or `{used}/{total}`.

The `script/port` dump/apply pair used for that pass lives in the scratchpad, not the repo. Its shape
is worth repeating for the next locale: diff `en` against the target for keys that are missing *or*
byte-identical while containing a Latin letter, translate the flat key->string map, then merge it back
while asserting that every `{placeholder}` and every `a | b` plural arm survives the round trip.

## Billing / plans / ChatwootHub removal

All of it is gone from the backend: telemetry, instance registration, the support widget,
pricing plans, Stripe leftovers, `BillingHelper`, and the `hub.2.chatwoot.com` push relay.
`StarchatsApp.enterprise?` already returned `true` unconditionally, so every account is
treated as enterprise.

**Push notifications now require your own Firebase.** The relay was the fallback when
`FIREBASE_PROJECT_ID` / `FIREBASE_CREDENTIALS` are unset — and they are unset here. Mobile
push stays down until you configure them.

Cosmos document auto-sync used to be keyed by plan, which meant accounts with no `plan_name`
never synced at all. It is now a single interval applied to every account
(`COSMOS_DOCUMENT_AUTO_SYNC_INTERVALS`, still accepts the old plan-keyed hash).

The frontend billing screen and `PaymentPendingBanner` were left in place: both are gated on
`isOnStarchatsCloud` / `installationTypes: [CLOUD]`, and `DEPLOYMENT_ENV` is `self-hosted`,
so they are already unreachable. Remove them during the dashboard port.

## v4.18.0 -> v4.20.3 port (branch release/v2.8.0-star)

One commit per tag (`chore: port upstream vX.Y.Z`), each made with `git cherry-pick -n` of the
translated upstream commit, then resolved by the merge policy in AGENTS.md. The test DB for this run
was `chatwoot_test418`. Ruby is now 3.4.13 (`.ruby-version`, `Gemfile`, `mise.toml`, the root
`Dockerfile`).

Rejected on purpose. Do not bring these back in a later port without a product decision:
- Copilot rework: ask bar, copilot settings pages and route, the `copilot` account setting, the
  sidebar entry, and the assistant index `approved_responses_count`/`inbox_ids`.
- Shopify storefront widget, custom app and `Shopify::OrderLookup`. Our Shopify controller stays.
- Voice/WhatsApp calling changes, including the call payload preload in `MessageSummaryLoader`.
- Billing, compliance, DPA, Stripe, premium features and Cloudflare.
- Embeddings-in-row migration, which used raw SQL.
- The upstream custom-role overlay in `starchat/app/listeners/starchat/action_cable_listener.rb`.
  Our `restricted_user_tokens` already handles custom roles, including team access, and the
  overlay dropped team agents.

Accepted with adaptation:
- `last_message_sort`: flag appended at the end of `features.yml`, enabled by default.
  `record_message_activity!` reads back only `last_message_at` instead of calling `reload`;
  `reload` cleared association caches the cosmos jobs rely on.
- Agent notification e-mails: our five pt_BR templates had literal `<`/`\"` escapes and
  rendered broken HTML. They are now decoded and use `| escape` the way upstream does.
- `Api::V1::Accounts::InboxesController#update` ran `update_channel` twice, a leftover from an
  earlier merge, and returned 500 on IMAP/SMTP errors. It is now one transaction.
- Help Center draft locales: our `_header`/`_mobile_menu` switchers use `public_locale_codes`.
- Cosmos contact prompt snippet: the attribute-data fence from upstream, keeping `| default:`.
- `config.active_support.message_serializer = :json`. Tokens signed by Marshal that are not
  plain ids or hashes stop verifying after deploy.

import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INSTALLATION_TYPES } from 'dashboard/constants/installationTypes';
import {
  CONVERSATION_PERMISSIONS,
  ROLES,
} from 'dashboard/constants/permissions';
import { frontendURL } from '../../../helper/URLHelper';

import CosmosPageRouteView from './pages/CosmosPageRouteView.vue';
import AssistantsIndexPage from './pages/AssistantsIndexPage.vue';
import AssistantEmptyStateIndex from './assistants/Index.vue';

import AssistantOverviewIndex from './assistants/overview/Index.vue';
import AssistantSettingsIndex from './assistants/settings/Index.vue';
import AssistantSystemSettingsIndex from './assistants/settings/System.vue';
import AssistantAudienceSettingsIndex from './assistants/settings/Audience.vue';
import AssistantScheduleSettingsIndex from './assistants/settings/Schedule.vue';
import AssistantInboxesIndex from './assistants/inboxes/Index.vue';
import AssistantPlaygroundIndex from './assistants/playground/Index.vue';
import AssistantGuardrailsIndex from './assistants/guardrails/Index.vue';
import AssistantSupervisionIndex from './assistants/supervision/Index.vue';
import AssistantSalesIndex from './assistants/sales/Index.vue';
import AssistantGuidelinesIndex from './assistants/guidelines/Index.vue';
import AssistantScenariosIndex from './assistants/scenarios/Index.vue';
import DocumentsIndex from './documents/Index.vue';
import ResponsesIndex from './responses/Index.vue';
import FaqSuggestionsIndex from './responses/FaqSuggestions.vue';
import CustomToolsIndex from './tools/Index.vue';

const meta = {
  permissions: ['administrator', 'agent'],
  featureFlag: FEATURE_FLAGS.COSMOS,
  installationTypes: [INSTALLATION_TYPES.CLOUD, INSTALLATION_TYPES.STARCHAT],
};

const faqSuggestionsMeta = {
  ...meta,
  permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
};

const metaCustomTools = {
  permissions: ['administrator', 'agent'],
  featureFlag: FEATURE_FLAGS.COSMOS_CUSTOM_TOOLS,
  installationTypes: [INSTALLATION_TYPES.CLOUD, INSTALLATION_TYPES.STARCHAT],
};

const metaV2 = {
  permissions: ['administrator', 'agent'],
  featureFlag: FEATURE_FLAGS.COSMOS_V2,
  installationTypes: [INSTALLATION_TYPES.CLOUD, INSTALLATION_TYPES.STARCHAT],
};

// Selling runs on the v2 agent, with the catalog.
const metaSales = { ...metaV2, featureFlag: FEATURE_FLAGS.CATALOG };

const assistantRoutes = [
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/overview'),
    component: AssistantOverviewIndex,
    name: 'cosmos_assistants_overview_index',
    meta,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/faqs'),
    component: ResponsesIndex,
    name: 'cosmos_assistants_responses_index',
    meta,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/documents'),
    component: DocumentsIndex,
    name: 'cosmos_assistants_documents_index',
    meta,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/tools'),
    component: CustomToolsIndex,
    name: 'cosmos_tools_index',
    meta: metaV2,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/scenarios'),
    component: AssistantScenariosIndex,
    name: 'cosmos_assistants_scenarios_index',
    meta: metaV2,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/playground'),
    component: AssistantPlaygroundIndex,
    name: 'cosmos_assistants_playground_index',
    meta,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/inboxes'),
    component: AssistantInboxesIndex,
    name: 'cosmos_assistants_inboxes_index',
    meta,
  },
  {
    path: frontendURL(
      'accounts/:accountId/cosmos/:assistantId/faqs/suggestions'
    ),
    component: FaqSuggestionsIndex,
    name: 'cosmos_assistants_faq_suggestions',
    meta: faqSuggestionsMeta,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/faqs/pending'),
    redirect: to => ({
      name: 'cosmos_assistants_faq_suggestions',
      params: to.params,
      query: to.query,
    }),
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/settings'),
    component: AssistantSettingsIndex,
    name: 'cosmos_assistants_settings_index',
    meta,
  },
  // Settings sub-pages
  {
    path: frontendURL(
      'accounts/:accountId/cosmos/:assistantId/settings/system'
    ),
    component: AssistantSystemSettingsIndex,
    name: 'cosmos_assistants_settings_system_index',
    meta,
  },
  {
    path: frontendURL(
      'accounts/:accountId/cosmos/:assistantId/settings/audience'
    ),
    component: AssistantAudienceSettingsIndex,
    name: 'cosmos_assistants_settings_audience_index',
    meta,
  },
  {
    path: frontendURL(
      'accounts/:accountId/cosmos/:assistantId/settings/schedule'
    ),
    component: AssistantScheduleSettingsIndex,
    name: 'cosmos_assistants_settings_schedule_index',
    meta,
  },
  {
    path: frontendURL(
      'accounts/:accountId/cosmos/:assistantId/settings/supervision'
    ),
    component: AssistantSupervisionIndex,
    name: 'cosmos_assistants_supervision_index',
    meta,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:assistantId/settings/sales'),
    component: AssistantSalesIndex,
    name: 'cosmos_assistants_sales_index',
    meta: metaSales,
  },
  {
    path: frontendURL(
      'accounts/:accountId/cosmos/:assistantId/settings/guardrails'
    ),
    component: AssistantGuardrailsIndex,
    name: 'cosmos_assistants_guardrails_index',
    meta: metaV2,
  },
  {
    path: frontendURL(
      'accounts/:accountId/cosmos/:assistantId/settings/guidelines'
    ),
    component: AssistantGuidelinesIndex,
    name: 'cosmos_assistants_guidelines_index',
    meta: metaV2,
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/assistants'),
    component: AssistantEmptyStateIndex,
    name: 'cosmos_assistants_create_index',
    meta: {
      permissions: ['administrator', 'agent'],
      installationTypes: [
        INSTALLATION_TYPES.CLOUD,
        INSTALLATION_TYPES.STARCHAT,
      ],
    },
  },
  {
    path: frontendURL('accounts/:accountId/cosmos/:navigationPath'),
    component: AssistantsIndexPage,
    name: 'cosmos_assistants_index',
    meta,
  },
];

export const routes = [
  {
    path: frontendURL('accounts/:accountId/cosmos'),
    component: CosmosPageRouteView,
    redirect: to => {
      return {
        name: 'cosmos_assistants_index',
        params: {
          navigationPath: 'cosmos_assistants_overview_index',
          ...to.params,
        },
      };
    },
    children: [...assistantRoutes],
  },
];

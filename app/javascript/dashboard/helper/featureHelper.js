const FEATURE_HELP_URLS = {
  agent_bots: 'https://starchats.com.br/hc/agent-bots',
  agents: 'https://starchats.com.br/hc/agents',
  audit_logs: 'https://starchats.com.br/hc/audit-logs',
  campaigns: 'https://starchats.com.br/hc/campaigns',
  canned_responses: 'https://starchats.com.br/hc/canned',
  channel_email: 'https://starchats.com.br/hc/email',
  channel_facebook: 'https://starchats.com.br/hc/fb',
  custom_attributes: 'https://starchats.com.br/hc/custom-attributes',
  dashboard_apps: 'https://starchats.com.br/hc/dashboard-apps',
  help_center: 'https://starchats.com.br/hc/help-center',
  inboxes: 'https://starchats.com.br/hc/inboxes',
  integrations: 'https://starchats.com.br/hc/integrations',
  labels: 'https://starchats.com.br/hc/labels',
  macros: 'https://starchats.com.br/hc/macros',
  reports: 'https://starchats.com.br/hc/reports',
  sla: 'https://starchats.com.br/hc/sla',
  team_management: 'https://starchats.com.br/hc/teams',
  webhook: 'https://starchats.com.br/hc/webhooks',
  whatsapp_templates:
    'https://starchats.com.br/hc/user-guide/articles/1754940076-whatsapp-templates',
  billing: 'https://starchats.com.br/pricing',
  saml: 'https://starchats.com.br/hc/saml',
  cosmos: 'https://starchats.com.br/cosmos-docs',
  cosmos_billing: 'https://starchats.com.br/hc/cosmos_billing',
};

export function getHelpUrlForFeature(featureName) {
  return FEATURE_HELP_URLS[featureName];
}

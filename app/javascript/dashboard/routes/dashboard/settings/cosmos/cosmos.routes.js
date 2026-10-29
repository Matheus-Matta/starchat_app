import { frontendURL } from '../../../../helper/URLHelper';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/cosmos'),
      meta: {
        permissions: ['administrator'],
      },
      component: SettingsWrapper,
      props: {
        headerTitle: 'COSMOS_SETTINGS.TITLE',
        icon: 'i-woot-cosmos',
        showNewButton: false,
      },
      children: [
        {
          path: '',
          name: 'cosmos_settings_index',
          component: Index,
          meta: {
            permissions: ['administrator'],
            featureFlag: FEATURE_FLAGS.COSMOS,
          },
        },
      ],
    },
  ],
};

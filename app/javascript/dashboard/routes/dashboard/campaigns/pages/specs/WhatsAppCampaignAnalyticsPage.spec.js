import { reactive, ref } from 'vue';
import { shallowMount } from '@vue/test-utils';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAccount } from 'dashboard/composables/useAccount';
import { useRoute, useRouter } from 'vue-router';
import Page from '../WhatsAppCampaignAnalyticsPage.vue';

vi.mock('dashboard/composables/useAccount');
vi.mock('dashboard/composables/usePolicy');
vi.mock('vue-router', () => ({ useRouter: vi.fn(), useRoute: vi.fn() }));
vi.mock('../WhatsAppCampaignAnalyticsContent.vue', () => ({
  default: { template: '<div>Analytics</div>' },
}));

describe('WhatsAppCampaignAnalyticsPage', () => {
  let featureEnabled;
  let currentAccount;
  let route;
  let replace;
  const contentExists = wrapper =>
    wrapper
      .findComponent({ name: 'WhatsAppCampaignAnalyticsContent' })
      .exists();

  beforeEach(() => {
    featureEnabled = ref(true);
    currentAccount = ref({ id: 1 });
    route = reactive({ name: 'campaigns_whatsapp_analytics' });
    replace = vi.fn();
    useRoute.mockReturnValue(route);
    useRouter.mockReturnValue({ replace });
    usePolicy.mockReturnValue({
      isFeatureFlagEnabled: () => featureEnabled.value,
    });
    useAccount.mockReturnValue({
      currentAccount,
      accountScopedRoute: name => ({ name, params: { accountId: 1 } }),
    });
  });

  it('mounts analytics when the feature is enabled', () => {
    const wrapper = shallowMount(Page);
    expect(contentExists(wrapper)).toBe(true);
    expect(replace).not.toHaveBeenCalled();
  });

  it('redirects to the campaign list when the feature is disabled', () => {
    featureEnabled.value = false;
    const wrapper = shallowMount(Page);
    expect(contentExists(wrapper)).toBe(false);
    expect(replace).toHaveBeenCalledWith({
      name: 'campaigns_whatsapp_index',
      params: { accountId: 1 },
    });
  });

  it.each([true, false])(
    'waits for account features before redirecting, eligible=%s',
    async eligible => {
      currentAccount.value = {};
      featureEnabled.value = false;
      const wrapper = shallowMount(Page);
      expect(replace).not.toHaveBeenCalled();

      featureEnabled.value = eligible;
      currentAccount.value = { id: 1 };
      await wrapper.vm.$nextTick();
      expect(contentExists(wrapper)).toBe(eligible);
      expect(replace).toHaveBeenCalledTimes(eligible ? 0 : 1);
    }
  );

  it('does not redirect another campaign page from its cached watcher', async () => {
    const wrapper = shallowMount(Page);
    route.name = 'campaigns_whatsapp_new';
    featureEnabled.value = false;
    await wrapper.vm.$nextTick();
    expect(replace).not.toHaveBeenCalled();
    route.name = 'campaigns_whatsapp_analytics';
    await wrapper.vm.$nextTick();
    expect(replace).toHaveBeenCalledTimes(1);
  });
});

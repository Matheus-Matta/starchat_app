import { mount } from '@vue/test-utils';
import SupervisionSettings from './SupervisionSettings.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

const dispatch = vi.hoisted(() => vi.fn());

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));

const mountSettings = config =>
  mount(SupervisionSettings, { props: { assistant: { id: 3, config } } });

const switchValues = wrapper =>
  wrapper.findAllComponents(Switch).map(item => item.props('modelValue'));

describe('SupervisionSettings', () => {
  beforeEach(() => dispatch.mockReset());

  it('starts with analysis and reply suggestions off, and the alert options on', () => {
    expect(switchValues(mountSettings({}))).toEqual([
      false,
      true,
      true,
      true,
      false,
    ]);
  });

  it('shows each option as saved', () => {
    const config = {
      feature_supervision: true,
      supervision_popup: false,
      supervision_bell: true,
      supervision_better_reply: false,
      feature_auto_reply_suggestion: true,
    };

    expect(switchValues(mountSettings(config))).toEqual([
      true,
      false,
      true,
      false,
      true,
    ]);
  });

  it('saves only the option that changed', async () => {
    const wrapper = mountSettings({ feature_supervision: true });

    await wrapper
      .findAllComponents(Switch)[2]
      .vm.$emit('update:modelValue', false);

    expect(dispatch).toHaveBeenCalledWith('cosmosAssistants/update', {
      id: 3,
      assistant: { config: { supervision_bell: false } },
    });
  });
});

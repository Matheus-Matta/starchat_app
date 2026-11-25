import { shallowMount } from '@vue/test-utils';
import Copilot from '../Copilot.vue';
import SidebarActionsHeader from 'dashboard/components-next/SidebarActionsHeader.vue';
import CopilotInput from '../CopilotInput.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ updateUISettings: vi.fn() }),
}));

const mountCopilot = (props = {}) =>
  shallowMount(Copilot, {
    props: {
      conversationInboxType: 'Channel::Whatsapp',
      assistants: [{ id: 1 }],
      ...props,
    },
    global: { mocks: { $t: key => key } },
  });

const headerButtons = wrapper =>
  wrapper.findComponent(SidebarActionsHeader).props('buttons');

describe('Copilot supervision', () => {
  it('offers the supervision alerts only to admins', () => {
    expect(
      headerButtons(mountCopilot()).map(button => button.key)
    ).not.toContain('supervision');
    expect(
      headerButtons(mountCopilot({ canSupervise: true })).map(
        button => button.key
      )
    ).toContain('supervision');
  });

  it('highlights the button when a new alert arrived', () => {
    const button = headerButtons(
      mountCopilot({ canSupervise: true, hasUnseenAlerts: true })
    ).find(item => item.key === 'supervision');

    expect(button.color).toBe('ruby');
  });

  it('switches to the supervision alerts from the header', async () => {
    const wrapper = mountCopilot({ canSupervise: true });

    await wrapper
      .findComponent(SidebarActionsHeader)
      .vm.$emit('click', 'supervision');

    expect(wrapper.emitted('toggleSupervision')).toHaveLength(1);
  });

  it('takes questions in supervision only once there is an alerts thread', () => {
    const props = { canSupervise: true, isSupervisionMode: true };

    expect(mountCopilot(props).findComponent(CopilotInput).exists()).toBe(
      false
    );
    expect(
      mountCopilot({ ...props, hasSupervisionThread: true })
        .findComponent(CopilotInput)
        .exists()
    ).toBe(true);
    expect(
      mountCopilot(props).findComponent(SidebarActionsHeader).props('title')
    ).toBe('COSMOS.COPILOT.SUPERVISION.TITLE');
  });
});

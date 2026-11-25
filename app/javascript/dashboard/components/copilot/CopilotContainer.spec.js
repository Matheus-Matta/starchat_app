import { nextTick, ref } from 'vue';
import { flushPromises, shallowMount } from '@vue/test-utils';
import CopilotContainer from './CopilotContainer.vue';
import { useAlert } from 'dashboard/composables';

const testState = vi.hoisted(() => ({
  dispatch: vi.fn(),
  refs: {},
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({ isEnterprise: true }),
}));
vi.mock('dashboard/composables/useUISettings', async () => {
  const { ref: createRef } = await import('vue');
  return {
    useUISettings: () => ({
      uiSettings: createRef({ is_copilot_panel_open: true }),
      updateUISettings: vi.fn(),
    }),
  };
});
vi.mock('@vueuse/core', () => ({
  useWindowSize: () => ({ width: ref(1024) }),
}));
vi.mock('dashboard/composables/store', async () => {
  const { ref: createRef } = await import('vue');
  const refs = {
    getCurrentUser: createRef({ id: 1 }),
    getCurrentRole: createRef('agent'),
    'cosmosAssistants/getRecords': createRef([{ id: 7 }]),
    'cosmosAssistants/getUIFlags': createRef({ fetchingList: false }),
    getCopilotAssistant: createRef(null),
    getSelectedChat: createRef({ id: 1 }),
    getLastEmailInSelectedChat: createRef({ message_type: 0 }),
    getCurrentAccountId: createRef(1),
    'accounts/isFeatureEnabledonAccount': createRef(() => true),
  };
  testState.refs = refs;
  testState.records = createRef([]);

  return {
    useMapGetter: key => refs[key],
    useStore: () => ({
      dispatch: testState.dispatch,
      getters: {
        'copilotMessages/getMessagesByThreadId': threadId =>
          threadId ? [{ id: threadId }] : [],
        get 'copilotMessages/getRecords'() {
          return testState.records.value;
        },
      },
    }),
  };
});

const mountComponent = () =>
  shallowMount(CopilotContainer, {
    global: {
      directives: { onClickOutside: {} },
      stubs: {
        Copilot: {
          name: 'Copilot',
          props: ['messages'],
          template: '<div />',
        },
      },
    },
  });

describe('CopilotContainer', () => {
  beforeEach(() => {
    testState.dispatch.mockReset();
    testState.dispatch.mockResolvedValue(undefined);
    testState.refs.getSelectedChat.value = { id: 1 };
    testState.records.value = [];
    useAlert.mockClear();
  });

  const supervisionAlert = (createdAt, popup = true) => ({
    id: 50,
    message_type: 'assistant',
    created_at: createdAt,
    copilot_thread: { id: 8, thread_type: 'supervision' },
    message: {
      content: 'Alert',
      supervision: { conversation_id: 12, agent_name: 'Bruno', popup },
    },
  });

  it('warns the admin on screen as soon as a supervision alert arrives', async () => {
    mountComponent();

    testState.records.value = [supervisionAlert(Date.now() / 1000 + 5)];
    await nextTick();

    expect(useAlert).toHaveBeenCalledWith(
      'COSMOS.COPILOT.SUPERVISION.POPUP',
      expect.objectContaining({
        type: 'link',
        to: expect.stringContaining('/conversations/12'),
      })
    );
  });

  it('stays quiet for alerts from before the page loaded or with the warning off', async () => {
    mountComponent();

    testState.records.value = [supervisionAlert(0)];
    await nextTick();
    testState.records.value = [
      { ...supervisionAlert(Date.now() / 1000 + 5, false), id: 51 },
    ];
    await nextTick();

    expect(useAlert).not.toHaveBeenCalled();
  });

  it('clears the selected thread when the conversation changes', async () => {
    testState.dispatch.mockImplementation(action =>
      action === 'copilotThreads/create'
        ? Promise.resolve({ id: 99 })
        : Promise.resolve()
    );
    const wrapper = mountComponent();
    const copilot = wrapper.findComponent({ name: 'Copilot' });

    copilot.vm.$emit('sendMessage', 'Draft a reply');
    await flushPromises();
    expect(copilot.props('messages')).toEqual([{ id: 99 }]);

    testState.refs.getSelectedChat.value = { id: 2 };
    await nextTick();

    expect(copilot.props('messages')).toEqual([]);
  });

  it('ignores a thread created for a conversation that is no longer selected', async () => {
    let resolveRequest;
    testState.dispatch.mockImplementation(action => {
      if (action !== 'copilotThreads/create') return Promise.resolve();
      return new Promise(resolve => {
        resolveRequest = resolve;
      });
    });
    const wrapper = mountComponent();
    const copilot = wrapper.findComponent({ name: 'Copilot' });

    copilot.vm.$emit('sendMessage', 'Draft a reply');
    await nextTick();
    testState.refs.getSelectedChat.value = { id: 2 };
    await nextTick();
    resolveRequest({ id: 99 });
    await flushPromises();

    expect(copilot.props('messages')).toEqual([]);
  });
});

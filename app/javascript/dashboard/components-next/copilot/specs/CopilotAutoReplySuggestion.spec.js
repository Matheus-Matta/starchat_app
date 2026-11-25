import { mount } from '@vue/test-utils';
import CopilotAutoReplySuggestion from '../CopilotAutoReplySuggestion.vue';

const state = vi.hoisted(() => ({
  records: [],
  lastMessage: null,
  emit: vi.fn(),
}));

vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => ({
      getters: {
        get 'copilotMessages/getRecords'() {
          return state.records;
        },
      },
    }),
    useMapGetter: () => computed(() => state.lastMessage),
  };
});
vi.mock('shared/helpers/mitt', () => ({ emitter: { emit: state.emit } }));

const suggestion = (overrides = {}) => ({
  id: 10,
  created_at: 200,
  message: { content: 'Your order ships today.', reply_suggestion: true },
  copilot_thread: { thread_type: 'reply_suggestion', conversation_id: 5 },
  ...overrides,
});

const mountComponent = () =>
  mount(CopilotAutoReplySuggestion, {
    props: { conversationId: 5, inboxType: 'Channel::Whatsapp' },
    global: {
      mocks: { $t: key => key },
      stubs: {
        Button: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

describe('CopilotAutoReplySuggestion', () => {
  beforeEach(() => {
    state.records = [suggestion()];
    state.lastMessage = { message_type: 0, created_at: 150 };
    state.emit.mockClear();
  });

  it('shows the reply drafted for this conversation after the customer wrote', () => {
    expect(mountComponent().text()).toContain('Your order ships today.');
  });

  it('hides once the agent replied, or for another conversation', () => {
    state.lastMessage = { message_type: 1, created_at: 300 };
    expect(mountComponent().text()).toBe('');

    state.lastMessage = { message_type: 0, created_at: 150 };
    state.records = [
      suggestion({
        copilot_thread: { thread_type: 'reply_suggestion', conversation_id: 9 },
      }),
    ];
    expect(mountComponent().text()).toBe('');
  });

  it('ignores a draft older than the customer latest message', () => {
    state.lastMessage = { message_type: 0, created_at: 250 };
    expect(mountComponent().text()).toBe('');
  });

  it('puts the draft in the editor and hides it', async () => {
    const wrapper = mountComponent();

    await wrapper.findAll('button')[0].trigger('click');

    expect(state.emit).toHaveBeenCalledWith(
      'insertIntoNormalEditor',
      'Your order ships today.'
    );
    expect(wrapper.text()).toBe('');
  });
});

import { flushPromises, shallowMount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import SalesReportAPI from 'dashboard/api/catalog/salesReport';
import { SALES_BREAKDOWN_NAMES } from 'dashboard/composables/useSalesBreakdowns';
import SalesReports from '../SalesReports.vue';
import SalesBreakdownReport from '../SalesBreakdownReport.vue';

const { route, replace } = vi.hoisted(() => ({ route: {}, replace: vi.fn() }));

vi.mock('vue-router', () => ({
  useRoute: () => route.value,
  useRouter: () => ({ replace }),
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: ref('en') }),
}));
vi.mock('vuex', () => ({ useStore: () => ({ dispatch: vi.fn() }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref([]),
}));
vi.mock('dashboard/api/catalog/salesReport', () => ({
  default: { get: vi.fn(), breakdown: vi.fn() },
}));
vi.mock('dashboard/api/catalog/categories', () => ({
  default: { get: async () => ({ data: { payload: [] } }) },
}));

vi.mock('dashboard/components/ui/DatePicker/DatePicker.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('dashboard/components-next/combobox/ComboBox.vue', () => ({
  default: {
    name: 'ComboBox',
    emits: ['update:modelValue'],
    template: '<div />',
  },
}));
vi.mock('shared/components/charts/BarChart.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../components/ReportHeader.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../components/DownloadReportButton.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../components/SalesRankingCard.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../components/SalesBreakdownTable.vue', () => ({
  default: {
    name: 'SalesBreakdownTable',
    props: ['rows'],
    template: '<div />',
  },
}));

const pendingRequest = signal => {
  let resolve;
  const promise = new Promise((complete, reject) => {
    resolve = complete;
    signal?.addEventListener('abort', () =>
      reject(Object.assign(new Error('Canceled'), { code: 'ERR_CANCELED' }))
    );
  });
  return { promise, resolve };
};

const report = {
  summary: { orders: 27 },
  cancelled: {},
  carts: {},
  by_day: [],
  by_hour: [],
  ...Object.fromEntries(SALES_BREAKDOWN_NAMES.map(name => [name, []])),
};

describe('sales reports', () => {
  let wrapper;

  beforeEach(() => {
    vi.resetAllMocks();
    route.value = reactive({
      query: { since: '1767225600', until: '1767311999' },
      params: { breakdown: 'by_city' },
    });
  });

  afterEach(() => {
    wrapper?.unmount();
  });

  it('cancels superseded filters and keeps loading until the newest request finishes', async () => {
    let previous;
    let latest;
    SalesReportAPI.get
      .mockImplementationOnce((params, { signal } = {}) => {
        previous = pendingRequest(signal);
        return previous.promise;
      })
      .mockImplementationOnce((params, { signal } = {}) => {
        latest = pendingRequest(signal);
        return latest.promise;
      });

    wrapper = shallowMount(SalesReports);
    const combobox = wrapper.findAllComponents({ name: 'ComboBox' });
    combobox[3].vm.$emit('update:model-value', 'ai');
    await flushPromises();

    expect(SalesReportAPI.get.mock.calls[0][1].signal.aborted).toBe(true);
    expect(SalesReportAPI.get.mock.calls[1][0]).toMatchObject({ source: 'ai' });
    expect(wrapper.text()).toContain('SALES_REPORTS.LOADING');
    latest.resolve({ data: report });
    previous.resolve({ data: { ...report, summary: { orders: 99 } } });
    await flushPromises();

    expect(wrapper.text()).toContain('27');
    expect(wrapper.text()).not.toContain('99');
    expect(wrapper.text()).not.toContain('SALES_REPORTS.LOADING');
    expect(useAlert).not.toHaveBeenCalled();
  });

  it('stops loading and surfaces a failed report request', async () => {
    SalesReportAPI.get.mockRejectedValueOnce(new Error('Unavailable'));
    wrapper = shallowMount(SalesReports);
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('SALES_REPORTS.ERROR');
    expect(wrapper.text()).not.toContain('SALES_REPORTS.LOADING');
  });

  it('replaces an in-flight breakdown when the route changes', async () => {
    SalesReportAPI.breakdown
      .mockImplementationOnce(
        (name, params, { signal } = {}) => pendingRequest(signal).promise
      )
      .mockResolvedValueOnce({ data: { rows: [{ key: 'ai', orders: 3 }] } });
    wrapper = shallowMount(SalesBreakdownReport);

    route.value.params.breakdown = 'by_source';
    await flushPromises();

    expect(SalesReportAPI.breakdown.mock.calls[0][2].signal.aborted).toBe(true);
    expect(SalesReportAPI.breakdown.mock.calls[1][0]).toBe('by_source');
    const table = wrapper.findComponent({ name: 'SalesBreakdownTable' });
    expect(table.props('rows')).toEqual([
      expect.objectContaining({ key: 'ai', orders: 3 }),
    ]);
    expect(useAlert).not.toHaveBeenCalled();
  });
});

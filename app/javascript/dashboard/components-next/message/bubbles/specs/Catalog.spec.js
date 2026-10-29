import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import Catalog from '../Catalog.vue';
import { provideMessageContext } from '../../provider.js';

const mountCatalog = contentAttributes => {
  const TestHost = defineComponent({
    components: { Catalog },
    setup() {
      provideMessageContext({
        content: ref('Can you deliver tomorrow?'),
        contentAttributes: ref(contentAttributes),
      });
    },
    template: '<Catalog />',
  });

  const i18n = createI18n({
    legacy: false,
    locale: 'en',
    messages: {
      en: {
        CATALOG: {
          BUBBLE: { PRODUCTS: 'Products', ORDER: 'Order', TOTAL: 'Total' },
        },
      },
    },
  });

  return mount(TestHost, {
    global: {
      plugins: [i18n],
      stubs: { BaseBubble: { template: '<div><slot /></div>' } },
    },
  });
};

describe('Catalog bubble', () => {
  it('shows a WhatsApp order with quantities and its total', () => {
    const wrapper = mountCatalog({
      catalogOrder: {
        items: [
          { sku: 'SOFA', name: 'Sofa', quantity: '2', price: '1000' },
          { sku: 'LAMP', name: 'Lamp', quantity: '1', price: '50.5' },
        ],
      },
    });

    expect(wrapper.text()).toContain('Order');
    expect(wrapper.text()).toContain('2x');
    expect(wrapper.text()).toContain('Sofa');
    expect(wrapper.text()).toMatch(/2.?050[.,]50/);
  });

  it('lists products sent to the customer without a total', () => {
    const wrapper = mountCatalog({
      catalogItems: [{ sku: 'SOFA', name: 'Sofa', price: '1800' }],
    });

    expect(wrapper.text()).toContain('Products');
    expect(wrapper.text()).toContain('Sofa');
    expect(wrapper.text()).not.toContain('Total');
  });
});

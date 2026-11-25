import catalogCartsAPI from '../catalog/carts';
import catalogContactCartsAPI from '../catalog/contactCarts';
import ApiClient from '../ApiClient';

describe('#CatalogCartsAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    post: vi.fn(() => Promise.resolve()),
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    vi.clearAllMocks();
  });

  it('is an api client scoped to conversations', () => {
    expect(catalogCartsAPI).toBeInstanceOf(ApiClient);
    expect(catalogCartsAPI.cartUrl(7)).toBe(
      '/api/v1/conversations/7/catalog_cart'
    );
  });

  it('adds an item offered with another one', () => {
    catalogCartsAPI.addItem(7, { variantId: 3, parentItemId: 9 });

    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/conversations/7/catalog_cart/items',
      { variant_id: 3, quantity: 1, parent_item_id: 9 }
    );
  });

  it('updates, removes and sends products', () => {
    catalogCartsAPI.updateItem(7, 4, 2);
    catalogCartsAPI.removeItem(7, 4);
    catalogCartsAPI.sendProducts(7, [3, 5], 'Options');

    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/conversations/7/catalog_cart/items/4',
      { quantity: 2 }
    );
    expect(axiosMock.delete).toHaveBeenCalledWith(
      '/api/v1/conversations/7/catalog_cart/items/4'
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/conversations/7/catalog_cart/send_products',
      { variant_ids: [3, 5], text: 'Options' }
    );
  });

  it('lists the carts of a contact', () => {
    catalogContactCartsAPI.get(12);

    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/contacts/12/catalog_carts'
    );
  });
});

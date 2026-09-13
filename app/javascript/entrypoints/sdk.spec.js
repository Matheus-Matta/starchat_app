import Cookies from 'js-cookie';
import { IFrameHelper } from '../sdk/IFrameHelper';
import './sdk';

vi.mock('../sdk/IFrameHelper', () => ({
  IFrameHelper: {
    createFrame: vi.fn(),
    sendMessage: vi.fn(),
  },
}));

describe('$starchats.setUser', () => {
  beforeEach(() => {
    delete window.$starchats;
    window.starchatsSettings = {};
    vi.spyOn(Cookies, 'get').mockReturnValue(undefined);
    vi.spyOn(Cookies, 'set').mockImplementation(() => {});

    window.starchatsSDK.run({
      baseUrl: 'https://app.starchats.com',
      websiteToken: 'website-token',
    });
  });

  afterEach(() => {
    delete window.$starchats;
    delete window.starchatsSettings;
    vi.restoreAllMocks();
  });

  it('updates the SDK identity synchronously', () => {
    const user = { name: 'Pranav' };

    const result = window.$starchats.setUser('first-user', user);

    expect(result).toBeUndefined();
    expect(window.$starchats.identifier).toBe('first-user');
    expect(window.$starchats.user).toBe(user);
    expect(IFrameHelper.sendMessage).toHaveBeenCalledWith('set-user', {
      identifier: 'first-user',
      user,
    });
  });

  it('keeps the latest identity after consecutive calls', () => {
    const firstUser = { name: 'First user' };
    const secondUser = { name: 'Second user' };

    window.$starchats.setUser('first-user', firstUser);
    window.$starchats.setUser('second-user', secondUser);

    expect(window.$starchats.identifier).toBe('second-user');
    expect(window.$starchats.user).toBe(secondUser);
    expect(IFrameHelper.sendMessage).toHaveBeenLastCalledWith('set-user', {
      identifier: 'second-user',
      user: secondUser,
    });
  });
});

export const TRANSLATION_PROVIDERS = {
  COSMOS: 'cosmos',
  GOOGLE: 'google_translate',
};

export const translationProvider = settings =>
  settings?.translation_provider || TRANSLATION_PROVIDERS.COSMOS;

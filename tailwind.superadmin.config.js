// The super admin stylesheet is built from its own files only; the shared theme comes from the root config.
const base = require('./tailwind.config');

// Super Admin keeps the Starchats brand color (#5138EE) instead of the dashboard brand.
module.exports = {
  ...base,
  theme: {
    ...base.theme,
    colors: {
      ...base.theme.colors,
      n: { ...base.theme.colors.n, brand: '#5138EE' },
    },
  },
  content: [
    './app/views/layouts/super_admin/**/*.erb',
    './app/views/super_admin/**/*.erb',
    './app/views/fields/**/*.erb',
    './app/views/installation/**/*.erb',
    './starchat/app/views/super_admin/**/*.erb',
    './starchat/app/views/fields/**/*.erb',
    './app/helpers/super_admin/*.{rb,yml}',
    './app/javascript/entrypoints/superadmin.js',
    './app/javascript/superadmin_pages/**/*.{vue,js}',
    './app/javascript/shared/components/charts/BarChart.vue',
  ],
};

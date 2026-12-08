const { defineConfig } = require('eslint/config');
const lwcConfig = require('@salesforce/eslint-config-lwc/recommended');

// Lint rules for the Lightning web components (npm run lint). There are no Aura components or LWC unit tests in this project.
module.exports = defineConfig([{ files: ['**/lwc/**/*.js'], extends: [lwcConfig] }]);

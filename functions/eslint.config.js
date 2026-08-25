'use strict';

module.exports = [
  {
    files: ['**/*.js'],
    ignores: ['node_modules/**'],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: 'commonjs',
      globals: {
        console: 'readonly',
        module: 'readonly',
        require: 'readonly',
        exports: 'readonly',
        process: 'readonly',
        __dirname: 'readonly',
      },
    },
    rules: {
      'curly': 'error',
      'eqeqeq': 'error',
      'no-unused-vars': ['error', {argsIgnorePattern: '^_'}],
      'quotes': ['error', 'single', {avoidEscape: true}],
      'semi': ['error', 'always'],
    },
  },
];

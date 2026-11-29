// eslint.config.js — ESLint 9 "flat config" for browser JS + jQuery
// Optional — only for repos that already use npm. Runs in the pipeline; nothing to install on laptops.
// npm i -D eslint @eslint/js globals eslint-config-prettier
import js from "@eslint/js";
import globals from "globals";
import prettier from "eslint-config-prettier";

export default [
  {
    ignores: ["**/lib/**", "**/vendor/**", "**/*.min.js", "**/bin/**", "**/obj/**", "wwwroot/lib/**"],
  },
  js.configs.recommended,
  {
    files: ["**/*.js"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "script", // use "module" if you use import/export
      globals: {
        ...globals.browser,
        ...globals.jquery, // $ and jQuery
      },
    },
    rules: {
      // ---- Bugs / null safety ----
      eqeqeq: ["error", "always", { null: "ignore" }], // === everywhere (x == null allowed)
      "no-unused-vars": ["error", { argsIgnorePattern: "^_" }],
      "no-undef": "error",
      "no-implicit-globals": "error",
      "no-shadow": "error",
      "no-unsafe-optional-chaining": "error",
      "require-await": "error",
      "no-console": ["warn", { allow: ["warn", "error"] }],

      // ---- Modern, readable JS ----
      "no-var": "error",
      "prefer-const": "error",
      "prefer-template": "warn",
      "object-shorthand": "warn",
      curly: ["error", "all"],

      // ---- Keep functions simple (KISS) ----
      complexity: ["warn", 10],
      "max-depth": ["warn", 3],
      "max-params": ["warn", 4],
      "max-lines-per-function": ["warn", { max: 60, skipBlankLines: true, skipComments: true }],
      "no-nested-ternary": "error",

      // ---- Security ----
      "no-eval": "error",
      "no-implied-eval": "error",
      "no-new-func": "error",
    },
  },
  prettier, // turns off rules that conflict with Prettier formatting
];

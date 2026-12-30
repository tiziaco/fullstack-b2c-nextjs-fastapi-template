import { defineConfig, globalIgnores } from "eslint/config"
import nextVitals from "eslint-config-next/core-web-vitals"
import nextTs from "eslint-config-next/typescript"

const eslintConfig = defineConfig([
  ...nextVitals,
  ...nextTs,
  {
    rules: {
      // The rules in web-app/CLAUDE.md, enforced: Core 3 removed these
      // components (the import still type-checks, then throws on render), and
      // AuthProvider from @app/auth is the only place ClerkProvider is mounted.
      "no-restricted-imports": [
        "error",
        {
          paths: [
            {
              name: "@clerk/nextjs",
              importNames: ["Protect", "SignedIn", "SignedOut"],
              message:
                'Core 3 removed it. Use <Show when="signed-in">, or useAppAuth() for the role.',
            },
            {
              name: "@clerk/nextjs",
              importNames: ["ClerkProvider"],
              message:
                "Mount AuthProvider from @app/auth inside <body> instead.",
            },
          ],
        },
      ],
    },
  },
  // Override default ignores of eslint-config-next.
  globalIgnores([
    // Default ignores of eslint-config-next:
    ".next/**",
    "out/**",
    "build/**",
    "next-env.d.ts",
  ]),
])

export default eslintConfig

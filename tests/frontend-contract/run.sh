#!/usr/bin/env bash
# Assembles contract/frontend over the 001A reference snapshot in a scratch dir, then:
#   1. strict type-check of every contract file
#   2. unit checks (contract_test.ts)
#   3. statistics parity against the seeded DB (only if API_URL is set; TEST_TARGET=local|development)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
WORK="$(mktemp -d)"
cp -r "$HERE/fixtures-001a/src" "$WORK/src"
cp -r "$ROOT/contract/frontend/src/." "$WORK/src/"
cp "$HERE/contract_test.ts" "$ROOT/tests/parity/parity_report.ts" "$ROOT/tests/lib/test-users.mjs" "$WORK/"
ln -s "$HERE/node_modules" "$WORK/node_modules"
echo '{"type":"module"}' > "$WORK/package.json"
cat > "$WORK/tsconfig.json" <<'JSON'
{ "compilerOptions": { "target": "ES2022", "module": "ESNext", "moduleResolution": "bundler", "jsx": "react-jsx",
    "strict": true, "noEmit": true, "skipLibCheck": true, "types": ["node"], "baseUrl": ".", "paths": { "@/*": ["./src/*"] },
    "lib": ["ES2022", "DOM"] },
  "include": ["src/data", "src/auth", "src/lib/supabase.ts", "src/hooks/useClubData.ts", "src/hooks/useAction.ts", "src/env.d.ts"] }
JSON
cat > "$WORK/src/env.d.ts" <<'TS'
interface ImportMeta { readonly env: Record<string, string | boolean | undefined> }
TS
cd "$WORK"
npx tsc -p tsconfig.json && echo "PASS contract type-check (strict)"
npx tsx contract_test.ts
if [[ -n "${API_URL:-}" ]]; then npx tsx parity_report.ts | tee "${PARITY_OUT:-/dev/null}"; fi

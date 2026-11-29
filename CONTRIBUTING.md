# Contributing to bulldotxyz

Contributions to contracts, tests, documentation, and the Next.js frontend are welcome.

## Development Workflow

1. Fork [`oak2005/bulldotxyz`](https://github.com/oak2005/bulldotxyz) and branch off `main`.
2. Make focused changes with clear [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `test:`, `chore:`, `ci:`).
3. Ensure all checks pass locally before opening a PR:

### Smart Contracts (`contracts/`)
```powershell
cd contracts
forge fmt --check
forge build --sizes
forge test --offline --no-match-contract BaseSepoliaForkTest
```
- Add unit tests (and fuzz/invariant assertions for AMM/math/vault state transitions).
- Every `external` and `public` function in `contracts/src/` must carry complete NatSpec comments (`@notice`, and `@param`/`@return` where helpful).
- Never commit `.env` files, private keys, or unbroadcast production addresses.

### Web App (`web/`)
```powershell
cd web
npm ci
npm run lint
npm run build
```

## Pull Requests

- Target `main` and complete the checklist in `.github/PULL_REQUEST_TEMPLATE.md`.
- Note whether ABIs (`web/src/config/abis.ts`) were regenerated after any Solidity interface change.

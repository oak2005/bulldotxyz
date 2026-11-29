## Summary
Brief explanation of what changed and why.

## Area(s) Changed
- [ ] Smart Contracts (`contracts/src`)
- [ ] Tests (`contracts/test`)
- [ ] Scripts / Config (`contracts/script`, `contracts/config`)
- [ ] Web Frontend (`web/src`)
- [ ] Documentation / CI

## Verification Checklist
- [ ] `cd contracts && forge fmt --check` passes
- [ ] `cd contracts && forge build --sizes` passes (all contracts <= 24,576 bytes)
- [ ] `cd contracts && forge test --offline` passes
- [ ] `cd web && npm run lint && npm run build` passes
- [ ] ABIs in `web/src/config/abis.ts` updated if any external interface changed
- [ ] NatSpec added/updated for every changed `external`/`public` Solidity function
- [ ] No private keys or `.env` files committed

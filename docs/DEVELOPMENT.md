# Local Development & Verification Guide

## Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation) (`forge`, `cast`, `anvil`)
- Node.js `>= 20` and `npm`

## Environment Setup

1. Copy placeholder environment templates when running deployments or custom RPC/WalletConnect overrides (never commit `.env` or `.env.local` files):
   - Root: `.env.example` -> `.env`
   - Contracts: `contracts/.env.example` -> `contracts/.env`
2. For Base Sepolia broadcasts, either import an encrypted Foundry keystore (`cast wallet import bulldot-testnet --interactive`) or configure `DEPLOYER_PRIVATE_KEY` in `contracts/.env`.

## Smart Contracts (`contracts/`)

```powershell
cd contracts

# Format check & compilation with EIP-170 bytecode size report
forge fmt --check
forge build --sizes

# Run full offline unit, continuity, pre-init, fuzz, fork, and 128k-call invariant test suites
forge test --offline

# Run offline suite excluding BaseSepoliaForkTest (matches CI)
forge test --offline --no-match-contract BaseSepoliaForkTest -vv

# Update gas benchmarks & check coverage
forge snapshot --offline --no-match-contract BaseSepoliaForkTest
forge coverage --ir-minimum --report summary --offline --no-match-contract BaseSepoliaForkTest
```

### Deploying to Base Sepolia (`84532`)

```powershell
cd contracts
forge script script/DeployV5.s.sol:DeployV5Script `
  --rpc-url https://base-sepolia-rpc.publicnode.com `
  --account bulldot-testnet `
  --sender 0xc96147c68ca8e153e70B3bC4745b8d974bDd212A `
  --broadcast `
  -vvv
```

See [`docs/DEPLOYMENTS.md`](./DEPLOYMENTS.md) for active V5 contract addresses and config files. Superseded V1–V4 scripts are archived in [`contracts/script/legacy/`](../contracts/script/legacy/).

## Web Application (`web/`)

```powershell
cd web
npm ci
npm run lint
npm run build
npm run dev
```

If contract ABIs in `contracts/src/` change, recompile with `forge build` and regenerate `web/src/config/abis.ts` from `contracts/out/`, keeping `BondingCurveLaunched` / `InstantPoolLaunched` at `FACTORY_ABI[0..1]` and `TokensPurchased` / `TokensSold` at `BONDING_CURVE_ABI[0..1]` for event filtering in `web/src/context/ProtocolContext.tsx`.

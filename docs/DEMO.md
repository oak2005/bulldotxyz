# Walkthrough & Demo Script

## 1. Automated End-to-End Base Sepolia Fork Demo (One Command)

Runs [`contracts/script/DemoFlow.s.sol`](../contracts/script/DemoFlow.s.sol) against Base Sepolia's canonical Uniswap v4 `PoolManager` (`0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`) without consuming real gas:

```powershell
cd contracts
forge script script/DemoFlow.s.sol:DemoFlowScript `
  --rpc-url https://base-sepolia-rpc.publicnode.com `
  --sender 0xc96147c68ca8e153e70B3bC4745b8d974bDd212A `
  -vvv
```

Or run the wrapper script:
```powershell
cd contracts
.\script\run-demo-base-sepolia.ps1
```

### What `DemoFlow.s.sol` Demonstrates
1. **Launch + Community Stock Treasury (`[1/6]`):** Deploys `BulldotFeeVault` (one-time `factoryLocked = true`), `BulldotFactory`, `BulldotRouter`, sets a demo share threshold, and launches `SDBULL` paired with `bCOIN` with `40%` (`4000 bps`) of creator fees routed to an immutable Stock Treasury.
2. **Detailed Pre-Trade Quote + Atomic ETH Swap (`[2/6]`):** Calls `BulldotRouter.getDetailedQuote` (returning itemized creator, protocol, pool, and ETH-hop fees) then executes `swapEthForTokens` (`ETH -> bCOIN -> SDBULL`) across Uniswap v4 `PoolManager` + `BulldotBondingCurve`.
3. **Mid-Curve Corporate Actions (`[3/6]`):** Triggers `bCOIN.simulateStockSplit(2e18)` (`2x`) and `bCOIN.applyDividendAdjustment(200)` (`+2%` -> `2.04x`), updates the equity feed, and trades cleanly mid-curve without reserve exhaustion.
4. **Compliance Policy Proof (`[4/6]`):** Blocks a test address on `bCOIN` and verifies `AddressBlocked(address)` revert handling via `PolicyRevertProbe`.
5. **Price-Continuous Graduation + Post-Grad v4 Swap (`[5/6]`):** Graduates `SDBULL` cleanly into Uniswap v4 at the final curve spot price, burns unmatched surplus tokens, and swaps `bCOIN -> SDBULL` on the newly initialized v4 pool.
6. **Transparent Treasury Ledger Settlement (`[6/6]`):** Calls `feeVault.settleTreasuryAllocation` and logs cumulative raw/share fees, pending balances, treasury purchase counts, and the `<= 10 bps` protocol fee cap.

---

## 2. Deploying V4 Contracts to Base Sepolia

Create `contracts/.env` from [`.env.example`](../.env.example) (or use the encrypted Foundry keystore `bulldot-testnet`):

```powershell
cd contracts
forge script script/DeployV4.s.sol:DeployV4Script `
  --rpc-url https://base-sepolia-rpc.publicnode.com `
  --account bulldot-testnet `
  --sender 0xc96147c68ca8e153e70B3bC4745b8d974bDd212A `
  --broadcast `
  -vvv
```

After broadcasting (completed for V4 at Base Sepolia blocks `65257290–65257293`):
1. Update `contracts/config/84532.json` (`deploymentBlock`, `factory`, `curveDeployer`, `router`, `feeVault`, `b20Registry`, and `verifiedB20Stocks`).
2. Update `web/src/config/contracts.ts` and `web/src/config/stocks.ts` with the matching V4 addresses.
3. Update `README.md` with the new Base Sepolia V4 block number and Basescan links.

---

## 3. Interactive Web App Demo (`web/`)

1. Visit [`https://web-oak14.vercel.app`](https://web-oak14.vercel.app) (or run `cd web && npm run dev` locally) and switch wallet to **Base Sepolia (`84532`)**.
2. **Get Testnet B20 Stock:** Mint mock `bCOIN`, `bNVDA`, `bAAPL`, or `bTSLA` via the in-app faucet (or hold Sepolia `ETH`).
3. **Launch Token (`/launch`):** Pick a B20 stock pair, choose Fair Bonding Curve or Instant v4 Pool, set creator fee (`<= 2.5%`), and allocate `0%–100%` to a **Community Stock Treasury**.
4. **Inspect Market & Swap (`/token/[address]`):** View live **Prices, Reference Feed & Stock Exposure** (`Spot vs Total-Return`, `US Market Open/Closed`, `+/-10%` beta simulation), bonding curve progress bar, and itemized pre-trade fee quote.
5. **Manage Fees & Redirect (`/dashboard`):** View `BulldotFeeVault`-backed recipient, claim accumulated B20 creator fees, redirect future fees to a Stock Treasury / DAO wallet (`feeVault.redirectFeeRecipient`), settle treasury allocations, or renounce management immutably.

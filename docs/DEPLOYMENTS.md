# Deployments & Network Configuration

## Base Sepolia Testnet (`84532`) — Live V5

Active **V5** contracts deployed across blocks `65686580–65686585` (`deploymentBlock = 65686580` in [`contracts/config/84532.json`](../contracts/config/84532.json); mirrored in [`web/src/config/contracts.ts`](../web/src/config/contracts.ts) and [`web/src/config/stocks.ts`](../web/src/config/stocks.ts)).

| Contract / Asset | Purpose | Address (Base Sepolia `84532`) |
| :--- | :--- | :--- |
| **`BulldotFactory`** | Launchpad gateway, B20 allowlist, per-stock configs, pre-init safe instant LP lock & retry | [`0x27769Cf321Fc1D3f152FfB4b553159FCDa667968`](https://sepolia.basescan.org/address/0x27769Cf321Fc1D3f152FfB4b553159FCDa667968) |
| **`BulldotRouter`** | Atomic 2-hop ETH↔Stock↔Token swaps, `extsload` quotes, `getDetailedQuote` | [`0xFC9C047927eA09486A60d8A3e2aA78ed5c3e2035`](https://sepolia.basescan.org/address/0xFC9C047927eA09486A60d8A3e2aA78ed5c3e2035) |
| **`BulldotFeeVault`** | Single-source fee recipient authority (`factoryLocked = true`), treasury split & claim ledger | [`0xddCFe3659FDA518C0861632333341dcdf092098e`](https://sepolia.basescan.org/address/0xddCFe3659FDA518C0861632333341dcdf092098e) |
| **`BulldotCurveDeployer`** | Stateless creation-bytecode helper deploying `BulldotBondingCurve` instances | [`0xfd98189229Dd31C9169165F0f2156F0606CF04EF`](https://sepolia.basescan.org/address/0xfd98189229Dd31C9169165F0f2156F0606CF04EF) |
| **`MockB20Registry`** | Mock CUSIP/ticker/feed registry | [`0x99813224EF359d79C03d7616151d18BFb35560ac`](https://sepolia.basescan.org/address/0x99813224EF359d79C03d7616151d18BFb35560ac) |
| **Uniswap v4 `PoolManager`** | Canonical Base Sepolia singleton AMM engine | [`0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408`](https://sepolia.basescan.org/address/0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408) |
| **Uniswap v4 `PositionManager`** | Canonical Base Sepolia v4 position manager | [`0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80`](https://sepolia.basescan.org/address/0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80) |
| **Canonical `Permit2`** | Token approval helper | [`0x000000000022D473030F116dDEE9F6B43aC78BA3`](https://sepolia.basescan.org/address/0x000000000022D473030F116dDEE9F6B43aC78BA3) |
| **Protocol Treasury** | Hard-capped `0.10%` Sepolia treasury (`0.00%` on Mainnet) | [`0xc96147c68ca8e153e70B3bC4745b8d974bDd212A`](https://sepolia.basescan.org/address/0xc96147c68ca8e153e70B3bC4745b8d974bDd212A) |
| **Mock `bCOIN` / Feed** | Coinbase Stock Mock & COIN/USD Feed | [`0x94a7A7304057F208fBe5d4Be6A52f520e32ad7ad`](https://sepolia.basescan.org/address/0x94a7A7304057F208fBe5d4Be6A52f520e32ad7ad) / [`0xF005E7FED6436CF4Fb688AaFdAa840b58824e657`](https://sepolia.basescan.org/address/0xF005E7FED6436CF4Fb688AaFdAa840b58824e657) |
| **Mock `bNVDA` / Feed** | NVIDIA Stock Mock & NVDA/USD Feed | [`0xC5C8bC24901b63e8D9A162bbc0b2fa7947eb5adB`](https://sepolia.basescan.org/address/0xC5C8bC24901b63e8D9A162bbc0b2fa7947eb5adB) / [`0x55F87d464E74a175b11F4Aa49d14d21d45167007`](https://sepolia.basescan.org/address/0x55F87d464E74a175b11F4Aa49d14d21d45167007) |
| **Mock `bAAPL` / Feed** | Apple Stock Mock & AAPL/USD Feed | [`0xD9F9Fe1490ab530049C94a96aDf554F9712A6711`](https://sepolia.basescan.org/address/0xD9F9Fe1490ab530049C94a96aDf554F9712A6711) / [`0x6D56D81E3F1F4BAa709deF66580Be9E95f4eD684`](https://sepolia.basescan.org/address/0x6D56D81E3F1F4BAa709deF66580Be9E95f4eD684) |
| **Mock `bTSLA` / Feed** | Tesla Stock Mock & TSLA/USD Feed | [`0x22E92da49D089219a0c5422d8D32235c0bd800F4`](https://sepolia.basescan.org/address/0x22E92da49D089219a0c5422d8D32235c0bd800F4) / [`0x3f28CCF46691836218253Be7F988D1d02e0cf355`](https://sepolia.basescan.org/address/0x3f28CCF46691836218253Be7F988D1d02e0cf355) |

## Protocol Fee Schedule

| Flow / Fee Type | Rate | Destination & Custody |
| :--- | :--- | :--- |
| **Creator Fee (Curve & Instant Init)** | `0% – 2.50%` (`<= 250 bps`, set at launch) | Routed through `BulldotFeeVault`, split between Creator & optional Community Stock Treasury (`0%–100%`) |
| **Protocol Treasury Fee (Curve only)** | `0.10%` (`10 bps` on Base Sepolia; `0 bps` on Mainnet, hard-capped `<= 10 bps`) | `protocolFeeRecipient` (skipped gracefully via `try/catch` if blocked by B20 policy) |
| **ETH <-> B20 Stock Hop (v4)** | `0.05%` (`500` pool fee, `tickSpacing = 10`) | Locked inside Uniswap v4 `PoolManager` LP positions |
| **Post-Graduation / Instant Swap (v4)** | `0.30%` (`3000` pool fee, `tickSpacing = 60`) | Permanently locked inside immutable curve / factory Uniswap v4 LP positions |

## Base Mainnet (`8453`) — Paused

Configured in [`contracts/config/8453.json`](../contracts/config/8453.json) with `protocolFeeBps = 0` and canonical Base Mainnet Uniswap v4 `PoolManager` (`0x498581fF718922c3f8e6Ac1447f5c0994264F0F9`). Mainnet launch remains paused until completing:

1. Production Coinbase B20 policy interface adapter (policy-ID `isAuthorized` checks and native precompiles).
2. Production equity and market-hours oracle feeds.
3. External third-party security audit.

Historical V1–V4 testnet milestones are archived in [`CHANGELOG.md`](../CHANGELOG.md).

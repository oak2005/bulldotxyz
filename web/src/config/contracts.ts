import { Address } from 'viem';

export interface ProtocolDeployment {
  chainId: number;
  networkName: string;
  poolManager: Address;
  positionManager: Address;
  permit2: Address;
  factory: Address;
  curveDeployer: Address;
  router: Address;
  feeVault: Address;
  b20Registry: Address;
  deploymentBlock: bigint;
  explorerUrl: string;
}

export const CONTRACT_CONFIGS: Record<number, ProtocolDeployment> = {
  // Base Sepolia (Chain ID 84532) — Live On-Chain V4 Deployment
  84532: {
    chainId: 84532,
    networkName: 'Base Sepolia',
    poolManager: '0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408',
    positionManager: '0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80',
    permit2: '0x000000000022D473030F116dDEE9F6B43aC78BA3',
    factory: '0x9F8da35B67464Bc2cBCb24C94DaE99aF3B5c8670',
    curveDeployer: '0x9A516d32C71Af9848Ec0A9f25Fd33fc2e2FF7104',
    router: '0x843cE4Ca6a6D9452D4600F898fa36FA997a0EC3f',
    feeVault: '0x3380C7C1591Ad08668eB99a0aBE0537bBc14C6d8',
    b20Registry: '0x09D5c51E945D3fA5e746E6390e357BB7b78e9559',
    deploymentBlock: BigInt(65257290),
    explorerUrl: 'https://sepolia.basescan.org',
  },
  // Base Mainnet (Chain ID 8453) — Paused pending official Coinbase B20 rollout
  8453: {
    chainId: 8453,
    networkName: 'Base Mainnet',
    poolManager: '0x498581fF718922c3f8e6Ac1447f5c0994264F0F9',
    positionManager: '0x7C40c31F41609b77Ecdc5222E42b8e3a2B79A63f',
    permit2: '0x000000000022D473030F116dDEE9F6B43aC78BA3',
    factory: '0x0000000000000000000000000000000000000000',
    curveDeployer: '0x0000000000000000000000000000000000000000',
    router: '0x0000000000000000000000000000000000000000',
    feeVault: '0x0000000000000000000000000000000000000000',
    b20Registry: '0x0000000000000000000000000000000000000000',
    deploymentBlock: BigInt(0),
    explorerUrl: 'https://basescan.org',
  },
};

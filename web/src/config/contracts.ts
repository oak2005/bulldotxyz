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
  // Base Sepolia (Chain ID 84532) — Live On-Chain V3 Deployment
  84532: {
    chainId: 84532,
    networkName: 'Base Sepolia',
    poolManager: '0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408',
    positionManager: '0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80',
    permit2: '0x000000000022D473030F116dDEE9F6B43aC78BA3',
    factory: '0xb76bCd134fCE9Eb35972f44F9AD23e90Dce0259E',
    curveDeployer: '0x00899472a8062B59aa285c230f23f4B92022b1E7',
    router: '0x93ec33F6d0518230a422e0E86818De5b3f26664B',
    feeVault: '0x65f7c8446843bda466b13481Ca34BBD1c0d24D1F',
    b20Registry: '0x72174675b860E412Be29440F60b05281Ca1a9B88',
    deploymentBlock: BigInt(65112879),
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

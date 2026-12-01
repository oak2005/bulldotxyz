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
  // Base Sepolia (Chain ID 84532) — Live On-Chain V5 Deployment
  84532: {
    chainId: 84532,
    networkName: 'Base Sepolia',
    poolManager: '0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408',
    positionManager: '0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80',
    permit2: '0x000000000022D473030F116dDEE9F6B43aC78BA3',
    factory: '0x27769Cf321Fc1D3f152FfB4b553159FCDa667968',
    curveDeployer: '0xfd98189229Dd31C9169165F0f2156F0606CF04EF',
    router: '0xFC9C047927eA09486A60d8A3e2aA78ed5c3e2035',
    feeVault: '0xddCFe3659FDA518C0861632333341dcdf092098e',
    b20Registry: '0x99813224EF359d79C03d7616151d18BFb35560ac',
    deploymentBlock: BigInt(65686580),
    explorerUrl: 'https://sepolia.basescan.org',
  },
  // Base Mainnet (Chain ID 8453) — Paused pending B20 interface adapter, production feeds, and audit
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

import '@nomicfoundation/hardhat-toolbox';
import 'hardhat-deploy';
import * as dotenv from 'dotenv';

import type { HardhatUserConfig } from 'hardhat/config';

dotenv.config();

const deployerAccounts = process.env.DEPLOYER_PRIVATE_KEY ? [process.env.DEPLOYER_PRIVATE_KEY] : [];
const polygonRpcUrl = process.env.POLYGON_AMOY_RPC_URL ?? '';
const mumbaiRpcUrl = process.env.MUMBAI_RPC_URL ?? '';

const config: HardhatUserConfig = {
  solidity: {
    version: '0.8.24',
    settings: {
      optimizer: {
        enabled: true,
        runs: 1_000,
      },
      viaIR: true,
    },
  },
  networks: {
    hardhat: {
      chainId: 31_337,
    },
    polygonAmoy: {
      chainId: 80_002,
      url: polygonRpcUrl,
      accounts: deployerAccounts,
    },
    // Kept for teams migrating deployments from the retired Polygon Mumbai testnet.
    mumbaiLegacy: {
      chainId: 80_001,
      url: mumbaiRpcUrl,
      accounts: deployerAccounts,
    },
  },
  namedAccounts: {
    deployer: {
      default: 0,
    },
  },
  etherscan: {
    apiKey: {
      polygonAmoy: process.env.POLYGONSCAN_API_KEY ?? '',
    },
  },
  paths: {
    sources: './contracts',
    tests: './test',
    deploy: './deploy',
    deployments: './deployments',
  },
  mocha: {
    timeout: 40_000,
  },
};

export default config;

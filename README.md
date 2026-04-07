# ArenaX Smart Contracts

Solidity contracts for the ArenaX reward economy, maintained by the Roastellar organization. The protocol issues backend-authorized reward NFTs, supports royalty-aware secondary sales, coordinates signed cross-chain transfers, and holds protocol funds behind role-based Treasury controls.

## Included contracts

| Contract | Responsibility |
| --- | --- |
| `RewardNFT` | EIP-712-authorized ERC-721 rewards with collection-level metadata, ERC-2981 royalties, supply limits, and bridge-only burn/restore hooks. |
| `Marketplace` | Non-custodial, fixed-price NFT listings with approval revalidation, royalty settlement, bounded platform fees, reentrancy protection, and an emergency pause. |
| `AssetBridge` | Emits deterministic outbound transfer requests and mints inbound rewards only after a configured source-chain and EIP-712 operator check. Each transfer ID is single-use. |
| `Treasury` | Role-governed native and ERC-20 deposits/releases with idempotent release IDs and a guardian-controlled circuit breaker. |

## Stack

- Solidity `0.8.24`
- Hardhat, TypeScript, Ethers.js, Mocha, and Chai
- OpenZeppelin Contracts v5
- GitHub Actions CI and Dependabot

## Getting started

```bash
npm install
npm run build
npm test
```

Copy `.env.example` to `.env` before using a non-local network. The Hardhat configuration includes Polygon Amoy (`polygonAmoy`) and a legacy Mumbai network entry (`mumbaiLegacy`) for historical deployment support.

## Contract operations

### Reward minting

The ArenaX backend signs a `MintRequest` typed-data payload containing `recipient`, `requestId`, and `deadline`. Any relayer may submit a valid signature; the request ID is marked consumed before the ERC-721 receiver callback, preventing mint replay.

`MINT_ADMIN_ROLE` can rotate the backend signer and collection metadata URI. `BRIDGE_ROLE` is reserved for the deployed `AssetBridge` contract.

### Marketplace settlement

Listings are non-custodial: sellers retain their NFT until purchase and must keep this marketplace approved. On settlement, the contract rechecks token ownership and approval, transfers the NFT, then sends ERC-2981 royalties, the platform fee, and seller proceeds. The operator can pause new listings and purchases in an incident.

### Bridging

An owner requests a bridge-out to an enabled destination chain, which burns the local reward and emits a transfer ID. An inbound mint requires an enabled source chain and a non-expired `BridgeIn` payload signed by `bridgeOperator`. The destination bridge contract and chain ID are bound into the EIP-712 domain; processed transfer IDs cannot be reused.

### Treasury

`TREASURER_ROLE` releases native assets or ERC-20 tokens using an immutable release identifier. Reusing a release ID reverts, which makes off-chain finance jobs safe to retry. A `GUARDIAN_ROLE` holder can pause releases; only the default admin can resume them.

## Repository layout

```text
contracts/
  AssetBridge.sol
  Marketplace.sol
  RewardNFT.sol
  Treasury.sol
  interfaces/IRewardNFTBridge.sol
test/
  AssetBridge.ts
  Marketplace.ts
  RewardNFT.ts
  Treasury.ts
.github/workflows/ci.yml
```

## Quality gates

Pull requests and pushes to `main` run formatting checks, Solidity compilation, and the Hardhat test suite in GitHub Actions. The tests cover signed reward minting, sale settlement and stale listings, bridge replay protection, and Treasury authorization/release behavior.

## Published change history

The implementation was merged through reviewed feature branches:

- [Optimize Reward NFT gas usage](https://github.com/roastellar-org/SmartContracts/pull/1)
- [Add Marketplace settlement and royalties](https://github.com/roastellar-org/SmartContracts/pull/9)
- [Implement Asset Bridge](https://github.com/roastellar-org/SmartContracts/pull/10)
- [Add Treasury controls and settlement releases](https://github.com/roastellar-org/SmartContracts/pull/11)

## Security notes

The contracts use custom errors, explicit role separation, EIP-712 signatures, replay guards, approval checks, checks-effects-interactions ordering, and reentrancy guards. They have not been independently audited; production deployments should be audited, use multisig role holders, and configure a monitored guardian before handling material value.

## License

MIT. See [LICENSE](LICENSE).

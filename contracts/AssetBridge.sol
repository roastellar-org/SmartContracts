// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

import {IRewardNFTBridge} from "./interfaces/IRewardNFTBridge.sol";

/// @title AssetBridge
/// @notice Coordinates ArenaX RewardNFT burn requests for approved destination chains.
contract AssetBridge is AccessControl {
    bytes32 public constant BRIDGE_ADMIN_ROLE = keccak256("BRIDGE_ADMIN_ROLE");

    error ZeroAddress();
    error DestinationChainDisabled(uint256 chainId);
    error DestinationMustDifferFromLocalChain();

    IRewardNFTBridge public immutable rewardNFT;
    uint256 private _nextOutboundNonce = 1;

    mapping(uint256 chainId => bool enabled) public destinationChainEnabled;

    event DestinationChainUpdated(uint256 indexed chainId, bool enabled);
    event BridgeOutRequested(
        bytes32 indexed transferId,
        uint256 indexed sourceChainId,
        uint256 indexed destinationChainId,
        uint256 tokenId,
        address owner,
        address recipient,
        uint256 nonce
    );

    constructor(address admin, address rewardNFT_) {
        if (admin == address(0) || rewardNFT_ == address(0)) revert ZeroAddress();

        rewardNFT = IRewardNFTBridge(rewardNFT_);
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(BRIDGE_ADMIN_ROLE, admin);
    }

    function requestBridgeOut(uint256 tokenId, uint256 destinationChainId, address recipient)
        external
        returns (bytes32 transferId)
    {
        if (recipient == address(0)) revert ZeroAddress();
        if (destinationChainId == block.chainid) revert DestinationMustDifferFromLocalChain();
        if (!destinationChainEnabled[destinationChainId]) revert DestinationChainDisabled(destinationChainId);

        uint256 nonce = _nextOutboundNonce++;
        transferId = keccak256(
            abi.encode(address(this), block.chainid, destinationChainId, tokenId, msg.sender, recipient, nonce)
        );

        rewardNFT.bridgeBurn(msg.sender, tokenId);
        emit BridgeOutRequested(transferId, block.chainid, destinationChainId, tokenId, msg.sender, recipient, nonce);
    }

    function setDestinationChain(uint256 chainId, bool enabled) external onlyRole(BRIDGE_ADMIN_ROLE) {
        if (chainId == block.chainid) revert DestinationMustDifferFromLocalChain();

        destinationChainEnabled[chainId] = enabled;
        emit DestinationChainUpdated(chainId, enabled);
    }
}

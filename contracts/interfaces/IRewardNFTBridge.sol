// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Minimal RewardNFT surface used by an authorized ArenaX bridge.
interface IRewardNFTBridge {
    function bridgeMint(address recipient, uint256 tokenId) external;

    function bridgeBurn(address owner, uint256 tokenId) external;
}

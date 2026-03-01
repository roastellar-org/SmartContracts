// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {IRewardNFTBridge} from "./interfaces/IRewardNFTBridge.sol";

/// @title AssetBridge
/// @notice Coordinates ArenaX RewardNFT burn requests for approved destination chains.
contract AssetBridge is AccessControl, EIP712, ReentrancyGuard {
    bytes32 public constant BRIDGE_ADMIN_ROLE = keccak256("BRIDGE_ADMIN_ROLE");
    bytes32 private constant BRIDGE_IN_TYPEHASH =
        keccak256("BridgeIn(bytes32 transferId,uint256 sourceChainId,address recipient,uint256 tokenId,uint256 deadline)");

    error ZeroAddress();
    error DestinationChainDisabled(uint256 chainId);
    error DestinationMustDifferFromLocalChain();
    error SourceMustDifferFromLocalChain();
    error SourceChainDisabled(uint256 chainId);
    error BridgeRequestExpired();
    error InvalidBridgeSignature();
    error BridgeTransferAlreadyProcessed(bytes32 transferId);
    error EmptyTransferId();

    IRewardNFTBridge public immutable rewardNFT;
    address public bridgeOperator;
    uint256 private _nextOutboundNonce = 1;

    mapping(uint256 chainId => bool enabled) public destinationChainEnabled;
    mapping(uint256 chainId => bool enabled) public sourceChainEnabled;
    mapping(bytes32 transferId => bool processed) private _processedTransfers;

    struct BridgeIn {
        bytes32 transferId;
        uint256 sourceChainId;
        address recipient;
        uint256 tokenId;
        uint256 deadline;
    }

    event DestinationChainUpdated(uint256 indexed chainId, bool enabled);
    event SourceChainUpdated(uint256 indexed chainId, bool enabled);
    event BridgeOperatorUpdated(address indexed previousOperator, address indexed newOperator);
    event BridgeInCompleted(
        bytes32 indexed transferId,
        uint256 indexed sourceChainId,
        uint256 indexed tokenId,
        address recipient
    );
    event BridgeOutRequested(
        bytes32 indexed transferId,
        uint256 indexed sourceChainId,
        uint256 indexed destinationChainId,
        uint256 tokenId,
        address owner,
        address recipient,
        uint256 nonce
    );

    constructor(address admin, address rewardNFT_, address bridgeOperator_)
        EIP712("ArenaX Asset Bridge", "1")
    {
        if (admin == address(0) || rewardNFT_ == address(0) || bridgeOperator_ == address(0)) revert ZeroAddress();

        rewardNFT = IRewardNFTBridge(rewardNFT_);
        bridgeOperator = bridgeOperator_;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(BRIDGE_ADMIN_ROLE, admin);
    }

    /// @notice Mints a token that an authorized operator has observed leaving a configured source chain.
    function completeBridgeIn(BridgeIn calldata bridgeIn, bytes calldata signature) external nonReentrant {
        if (bridgeIn.recipient == address(0)) revert ZeroAddress();
        if (bridgeIn.transferId == bytes32(0)) revert EmptyTransferId();
        if (!sourceChainEnabled[bridgeIn.sourceChainId]) revert SourceChainDisabled(bridgeIn.sourceChainId);
        if (block.timestamp > bridgeIn.deadline) revert BridgeRequestExpired();
        if (_processedTransfers[bridgeIn.transferId]) revert BridgeTransferAlreadyProcessed(bridgeIn.transferId);

        bytes32 digest = _bridgeInDigest(bridgeIn);
        if (!SignatureChecker.isValidSignatureNow(bridgeOperator, digest, signature)) revert InvalidBridgeSignature();

        _processedTransfers[bridgeIn.transferId] = true;
        rewardNFT.bridgeMint(bridgeIn.recipient, bridgeIn.tokenId);

        emit BridgeInCompleted(bridgeIn.transferId, bridgeIn.sourceChainId, bridgeIn.tokenId, bridgeIn.recipient);
    }

    function isBridgeTransferProcessed(bytes32 transferId) external view returns (bool) {
        return _processedTransfers[transferId];
    }

    function bridgeInDigest(BridgeIn calldata bridgeIn) external view returns (bytes32) {
        return _bridgeInDigest(bridgeIn);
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

    function setSourceChain(uint256 chainId, bool enabled) external onlyRole(BRIDGE_ADMIN_ROLE) {
        if (chainId == block.chainid) revert SourceMustDifferFromLocalChain();

        sourceChainEnabled[chainId] = enabled;
        emit SourceChainUpdated(chainId, enabled);
    }

    function setBridgeOperator(address newBridgeOperator) external onlyRole(BRIDGE_ADMIN_ROLE) {
        if (newBridgeOperator == address(0)) revert ZeroAddress();

        emit BridgeOperatorUpdated(bridgeOperator, newBridgeOperator);
        bridgeOperator = newBridgeOperator;
    }

    function _bridgeInDigest(BridgeIn calldata bridgeIn) private view returns (bytes32) {
        return _hashTypedDataV4(
            keccak256(
                abi.encode(
                    BRIDGE_IN_TYPEHASH,
                    bridgeIn.transferId,
                    bridgeIn.sourceChainId,
                    bridgeIn.recipient,
                    bridgeIn.tokenId,
                    bridgeIn.deadline
                )
            )
        );
    }
}

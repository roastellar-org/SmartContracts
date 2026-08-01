// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

/// @title RewardNFT
/// @notice ArenaX achievement rewards authorized by a backend EIP-712 signature.
/// @dev Token metadata is served from a mutable collection base URI to avoid a per-token URI storage write.
contract RewardNFT is ERC721, ERC2981, EIP712, AccessControl {
    bytes32 public constant MINT_ADMIN_ROLE = keccak256("MINT_ADMIN_ROLE");
    bytes32 public constant BRIDGE_ROLE = keccak256("BRIDGE_ROLE");

    bytes32 private constant MINT_REQUEST_TYPEHASH =
        keccak256("MintRequest(address recipient,bytes32 requestId,uint256 deadline)");

    error ZeroAddress();
    error MaxSupplyCannotBeZero();
    error RewardSupplyExhausted();
    error MintRequestExpired();
    error InvalidMintSignature();
    error MintRequestAlreadyProcessed(bytes32 requestId);
    error TokenAlreadyExists(uint256 tokenId);
    error TokenNotOwnedBy(uint256 tokenId, address expectedOwner);

    uint256 public immutable maxSupply;
    uint256 private _nextTokenId = 1;
    uint256 private _activeSupply;

    address public backendSigner;
    string private _collectionBaseURI;
    mapping(bytes32 requestId => bool processed) private _processedRequests;

    event RewardMinted(address indexed recipient, uint256 indexed tokenId, bytes32 indexed requestId);
    event BackendSignerUpdated(address indexed previousSigner, address indexed newSigner);
    event BaseURIUpdated(string previousURI, string newURI);
    event BridgeRewardMinted(address indexed recipient, uint256 indexed tokenId);
    event BridgeRewardBurned(address indexed owner, uint256 indexed tokenId);

    constructor(
        address admin,
        address backendSigner_,
        uint256 maxSupply_,
        string memory baseURI_,
        address royaltyRecipient,
        uint96 royaltyBps
    ) ERC721("ArenaX Reward", "ARX-R") EIP712("ArenaX Reward", "1") {
        if (admin == address(0) || backendSigner_ == address(0) || royaltyRecipient == address(0)) revert ZeroAddress();
        if (maxSupply_ == 0) revert MaxSupplyCannotBeZero();

        maxSupply = maxSupply_;
        backendSigner = backendSigner_;
        _collectionBaseURI = baseURI_;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(MINT_ADMIN_ROLE, admin);
        _setDefaultRoyalty(royaltyRecipient, royaltyBps);
    }

    /// @notice Mints a reward after checking the backend's typed-data authorization.
    function mintReward(
        address recipient,
        bytes32 requestId,
        uint256 deadline,
        bytes calldata signature
    ) external returns (uint256 tokenId) {
        if (block.timestamp > deadline) revert MintRequestExpired();
        if (_processedRequests[requestId]) revert MintRequestAlreadyProcessed(requestId);

        bytes32 digest = _hashTypedDataV4(
            keccak256(abi.encode(MINT_REQUEST_TYPEHASH, recipient, requestId, deadline))
        );
        if (!SignatureChecker.isValidSignatureNow(backendSigner, digest, signature)) revert InvalidMintSignature();

        // Mark before _safeMint to make a receiver callback unable to replay this authorization.
        _processedRequests[requestId] = true;
        tokenId = _mintNext(recipient);

        emit RewardMinted(recipient, tokenId, requestId);
    }

    function setBackendSigner(address newBackendSigner) external onlyRole(MINT_ADMIN_ROLE) {
        if (newBackendSigner == address(0)) revert ZeroAddress();

        emit BackendSignerUpdated(backendSigner, newBackendSigner);
        backendSigner = newBackendSigner;
    }

    function setBaseURI(string calldata newBaseURI) external onlyRole(MINT_ADMIN_ROLE) {
        emit BaseURIUpdated(_collectionBaseURI, newBaseURI);
        _collectionBaseURI = newBaseURI;
    }

    function setDefaultRoyalty(address receiver, uint96 feeNumerator) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (receiver == address(0)) revert ZeroAddress();
        _setDefaultRoyalty(receiver, feeNumerator);
    }

    function totalSupply() external view returns (uint256) {
        return _activeSupply;
    }

    function nextTokenId() external view returns (uint256) {
        return _nextTokenId;
    }

    function isMintRequestProcessed(bytes32 requestId) external view returns (bool) {
        return _processedRequests[requestId];
    }

    /// @notice Restores a token arriving from another ArenaX chain.
    /// @dev Only an approved bridge may invoke this function after its own transfer proof verification.
    function bridgeMint(address recipient, uint256 tokenId) external onlyRole(BRIDGE_ROLE) {
        if (_ownerOf(tokenId) != address(0)) revert TokenAlreadyExists(tokenId);

        _mintSpecific(recipient, tokenId);
        emit BridgeRewardMinted(recipient, tokenId);
    }

    /// @notice Destroys a token leaving this chain, preserving its ID for destination-chain minting.
    function bridgeBurn(address owner, uint256 tokenId) external onlyRole(BRIDGE_ROLE) {
        if (_ownerOf(tokenId) != owner) revert TokenNotOwnedBy(tokenId, owner);

        unchecked {
            --_activeSupply;
        }
        _burn(tokenId);
        emit BridgeRewardBurned(owner, tokenId);
    }

    function _baseURI() internal view override returns (string memory) {
        return _collectionBaseURI;
    }

    function _mintNext(address recipient) private returns (uint256 tokenId) {
        tokenId = _nextTokenId;
        _mintSpecific(recipient, tokenId);
    }

    function _mintSpecific(address recipient, uint256 tokenId) private {
        if (recipient == address(0)) revert ZeroAddress();
        if (_activeSupply == maxSupply) revert RewardSupplyExhausted();

        unchecked {
            if (tokenId >= _nextTokenId) _nextTokenId = tokenId + 1;
            ++_activeSupply;
        }
        _safeMint(recipient, tokenId);
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC2981, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}

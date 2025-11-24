// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {ERC721URIStorage} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";

/// @title RewardNFT
/// @notice Achievement and participation rewards issued by the ArenaX backend.
contract RewardNFT is ERC721, ERC721URIStorage, ERC2981, EIP712, AccessControl {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    error RewardSupplyExhausted();
    error MintRequestExpired();
    error InvalidMintSignature();
    error MintRequestAlreadyProcessed(bytes32 requestId);

    bytes32 private constant MINT_REQUEST_TYPEHASH =
        keccak256("MintRequest(address recipient,bytes32 metadataHash,bytes32 requestId,uint256 deadline)");

    uint256 private _nextTokenId = 1;
    uint256 public immutable maxSupply;
    address public backendSigner;
    mapping(bytes32 requestId => bool processed) private _processedRequests;

    event RewardMinted(address indexed recipient, uint256 indexed tokenId, string metadataURI);
    event BackendSignerUpdated(address indexed previousSigner, address indexed newSigner);

    constructor(address admin, address backendSigner_, uint256 maxSupply_, address royaltyRecipient, uint96 royaltyBps)
        ERC721("ArenaX Reward", "ARX-R")
        EIP712("ArenaX Reward", "1")
    {
        maxSupply = maxSupply_;
        backendSigner = backendSigner_;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(MINTER_ROLE, admin);
        _setDefaultRoyalty(royaltyRecipient, royaltyBps);
    }

    /// @notice Issues a reward NFT after the ArenaX service has finalized a match.
    function mintReward(
        address recipient,
        string calldata metadataURI,
        bytes32 requestId,
        uint256 deadline,
        bytes calldata signature
    ) external returns (uint256 tokenId) {
        if (_nextTokenId > maxSupply) revert RewardSupplyExhausted();
        if (block.timestamp > deadline) revert MintRequestExpired();
        if (_processedRequests[requestId]) revert MintRequestAlreadyProcessed(requestId);

        bytes32 digest = _hashTypedDataV4(
            keccak256(abi.encode(MINT_REQUEST_TYPEHASH, recipient, keccak256(bytes(metadataURI)), requestId, deadline))
        );
        if (!SignatureChecker.isValidSignatureNow(backendSigner, digest, signature)) revert InvalidMintSignature();

        // Mark before _safeMint so a receiver callback cannot replay the signed request.
        _processedRequests[requestId] = true;
        tokenId = _nextTokenId++;
        _safeMint(recipient, tokenId);
        _setTokenURI(tokenId, metadataURI);

        emit RewardMinted(recipient, tokenId, metadataURI);
    }

    function setBackendSigner(address newBackendSigner) external onlyRole(DEFAULT_ADMIN_ROLE) {
        emit BackendSignerUpdated(backendSigner, newBackendSigner);
        backendSigner = newBackendSigner;
    }

    function isMintRequestProcessed(bytes32 requestId) external view returns (bool) {
        return _processedRequests[requestId];
    }

    function tokenURI(uint256 tokenId) public view override(ERC721, ERC721URIStorage) returns (string memory) {
        return super.tokenURI(tokenId);
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC721URIStorage, ERC2981, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}

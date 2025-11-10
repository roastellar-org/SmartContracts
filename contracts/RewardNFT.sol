// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {ERC721URIStorage} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";

/// @title RewardNFT
/// @notice Achievement and participation rewards issued by the ArenaX backend.
contract RewardNFT is ERC721, ERC721URIStorage, ERC2981, AccessControl {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    error RewardSupplyExhausted();

    uint256 private _nextTokenId = 1;
    uint256 public immutable maxSupply;

    event RewardMinted(address indexed recipient, uint256 indexed tokenId, string metadataURI);

    constructor(address admin, uint256 maxSupply_, address royaltyRecipient, uint96 royaltyBps) ERC721("ArenaX Reward", "ARX-R") {
        maxSupply = maxSupply_;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(MINTER_ROLE, admin);
        _setDefaultRoyalty(royaltyRecipient, royaltyBps);
    }

    /// @notice Issues a reward NFT after the ArenaX service has finalized a match.
    function mintReward(address recipient, string calldata metadataURI) external onlyRole(MINTER_ROLE) returns (uint256 tokenId) {
        if (_nextTokenId > maxSupply) revert RewardSupplyExhausted();

        tokenId = _nextTokenId++;
        _safeMint(recipient, tokenId);
        _setTokenURI(tokenId, metadataURI);

        emit RewardMinted(recipient, tokenId, metadataURI);
    }

    function tokenURI(uint256 tokenId) public view override(ERC721, ERC721URIStorage) returns (string memory) {
        return super.tokenURI(tokenId);
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC721URIStorage, ERC2981, AccessControl) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";

/// @title Marketplace
/// @notice Non-custodial fixed-price listings for ArenaX NFT rewards.
contract Marketplace is AccessControl, ReentrancyGuard {
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    error ZeroAddress();
    error PriceMustBePositive();
    error ExpiryMustBeInFuture();
    error NotTokenOwner();
    error ListingNotFound(bytes32 listingId);
    error NotListingSeller();
    error ListingExpired(bytes32 listingId);
    error IncorrectPayment(uint256 expected, uint256 received);
    error SellerNoLongerOwnsToken();

    struct Listing {
        address seller;
        address nft;
        uint256 tokenId;
        uint256 price;
        uint256 expiresAt;
    }

    mapping(bytes32 listingId => Listing listing) private _listings;

    event Listed(
        bytes32 indexed listingId,
        address indexed nft,
        uint256 indexed tokenId,
        address seller,
        uint256 price,
        uint256 expiresAt
    );
    event ListingCancelled(bytes32 indexed listingId, address indexed seller);
    event Purchased(bytes32 indexed listingId, address indexed buyer, address indexed seller, uint256 price);

    constructor(address admin) {
        if (admin == address(0)) revert ZeroAddress();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);
    }

    function list(address nft, uint256 tokenId, uint256 price, uint256 expiresAt) external returns (bytes32 listingId) {
        if (nft == address(0)) revert ZeroAddress();
        if (price == 0) revert PriceMustBePositive();
        if (expiresAt <= block.timestamp) revert ExpiryMustBeInFuture();
        if (IERC721(nft).ownerOf(tokenId) != msg.sender) revert NotTokenOwner();

        listingId = listingIdFor(nft, tokenId);
        _listings[listingId] = Listing({
            seller: msg.sender,
            nft: nft,
            tokenId: tokenId,
            price: price,
            expiresAt: expiresAt
        });

        emit Listed(listingId, nft, tokenId, msg.sender, price, expiresAt);
    }

    function cancelListing(bytes32 listingId) external {
        Listing memory listing = _listings[listingId];
        if (listing.seller == address(0)) revert ListingNotFound(listingId);
        if (listing.seller != msg.sender) revert NotListingSeller();

        delete _listings[listingId];
        emit ListingCancelled(listingId, msg.sender);
    }

    function buy(bytes32 listingId) external payable nonReentrant {
        Listing memory listing = _listings[listingId];
        if (listing.seller == address(0)) revert ListingNotFound(listingId);
        if (block.timestamp > listing.expiresAt) revert ListingExpired(listingId);
        if (msg.value != listing.price) revert IncorrectPayment(listing.price, msg.value);
        if (IERC721(listing.nft).ownerOf(listing.tokenId) != listing.seller) revert SellerNoLongerOwnsToken();

        // Clear the listing before either the NFT receiver hook or the payout can make an external call.
        delete _listings[listingId];
        IERC721(listing.nft).safeTransferFrom(listing.seller, msg.sender, listing.tokenId);
        Address.sendValue(payable(listing.seller), msg.value);

        emit Purchased(listingId, msg.sender, listing.seller, msg.value);
    }

    function getListing(bytes32 listingId) external view returns (Listing memory) {
        return _listings[listingId];
    }

    function listingIdFor(address nft, uint256 tokenId) public pure returns (bytes32) {
        return keccak256(abi.encode(nft, tokenId));
    }
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";

/// @title Marketplace
/// @notice Non-custodial fixed-price listings for ArenaX NFT rewards.
contract Marketplace is AccessControl, ReentrancyGuard, Pausable {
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
    error MarketplaceNotApproved();
    error FeeTooHigh(uint96 feeBps);
    error RoyaltyExceedsSalePrice();

    struct Listing {
        address seller;
        address nft;
        uint256 tokenId;
        uint256 price;
        uint256 expiresAt;
    }

    mapping(bytes32 listingId => Listing listing) private _listings;

    uint96 public platformFeeBps;
    address public feeRecipient;
    uint96 private constant MAX_PLATFORM_FEE_BPS = 1_000;
    uint256 private constant BPS_DENOMINATOR = 10_000;

    event Listed(
        bytes32 indexed listingId,
        address indexed nft,
        uint256 indexed tokenId,
        address seller,
        uint256 price,
        uint256 expiresAt
    );
    event ListingCancelled(bytes32 indexed listingId, address indexed seller);
    event Purchased(
        bytes32 indexed listingId,
        address indexed buyer,
        address indexed seller,
        uint256 price,
        uint256 royaltyAmount,
        uint256 platformFee
    );
    event PlatformFeeUpdated(address indexed recipient, uint96 feeBps);

    constructor(address admin, address feeRecipient_, uint96 platformFeeBps_) {
        if (admin == address(0) || feeRecipient_ == address(0)) revert ZeroAddress();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);
        _setPlatformFee(feeRecipient_, platformFeeBps_);
    }

    function list(address nft, uint256 tokenId, uint256 price, uint256 expiresAt)
        external
        whenNotPaused
        returns (bytes32 listingId)
    {
        if (nft == address(0)) revert ZeroAddress();
        if (price == 0) revert PriceMustBePositive();
        if (expiresAt <= block.timestamp) revert ExpiryMustBeInFuture();
        if (IERC721(nft).ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        if (!_isApprovedForMarketplace(IERC721(nft), msg.sender, tokenId)) revert MarketplaceNotApproved();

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

    function buy(bytes32 listingId) external payable nonReentrant whenNotPaused {
        Listing memory listing = _listings[listingId];
        if (listing.seller == address(0)) revert ListingNotFound(listingId);
        if (block.timestamp > listing.expiresAt) revert ListingExpired(listingId);
        if (msg.value != listing.price) revert IncorrectPayment(listing.price, msg.value);
        if (IERC721(listing.nft).ownerOf(listing.tokenId) != listing.seller) revert SellerNoLongerOwnsToken();
        if (!_isApprovedForMarketplace(IERC721(listing.nft), listing.seller, listing.tokenId)) revert MarketplaceNotApproved();

        // Clear the listing before either the NFT receiver hook or the payout can make an external call.
        delete _listings[listingId];
        IERC721(listing.nft).safeTransferFrom(listing.seller, msg.sender, listing.tokenId);

        (address royaltyReceiver, uint256 royaltyAmount) = _royaltyInfo(listing.nft, listing.tokenId, msg.value);
        uint256 platformFee = (msg.value * platformFeeBps) / BPS_DENOMINATOR;
        if (royaltyAmount + platformFee > msg.value) revert RoyaltyExceedsSalePrice();

        if (royaltyAmount != 0) Address.sendValue(payable(royaltyReceiver), royaltyAmount);
        if (platformFee != 0) Address.sendValue(payable(feeRecipient), platformFee);
        Address.sendValue(payable(listing.seller), msg.value - royaltyAmount - platformFee);

        emit Purchased(listingId, msg.sender, listing.seller, msg.value, royaltyAmount, platformFee);
    }

    function setPlatformFee(address newFeeRecipient, uint96 newPlatformFeeBps) external onlyRole(OPERATOR_ROLE) {
        if (newFeeRecipient == address(0)) revert ZeroAddress();
        _setPlatformFee(newFeeRecipient, newPlatformFeeBps);
    }

    function pause() external onlyRole(OPERATOR_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(OPERATOR_ROLE) {
        _unpause();
    }

    function getListing(bytes32 listingId) external view returns (Listing memory) {
        return _listings[listingId];
    }

    function listingIdFor(address nft, uint256 tokenId) public pure returns (bytes32) {
        return keccak256(abi.encode(nft, tokenId));
    }

    function _setPlatformFee(address recipient, uint96 feeBps) private {
        if (feeBps > MAX_PLATFORM_FEE_BPS) revert FeeTooHigh(feeBps);

        feeRecipient = recipient;
        platformFeeBps = feeBps;
        emit PlatformFeeUpdated(recipient, feeBps);
    }

    function _royaltyInfo(address nft, uint256 tokenId, uint256 salePrice)
        private
        view
        returns (address receiver, uint256 amount)
    {
        try IERC2981(nft).royaltyInfo(tokenId, salePrice) returns (address royaltyReceiver, uint256 royaltyAmount) {
            return (royaltyReceiver, royaltyAmount);
        } catch {
            return (address(0), 0);
        }
    }

    function _isApprovedForMarketplace(IERC721 nft, address owner, uint256 tokenId) private view returns (bool) {
        return nft.getApproved(tokenId) == address(this) || nft.isApprovedForAll(owner, address(this));
    }
}

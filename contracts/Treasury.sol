// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";

/// @title Treasury
/// @notice Controlled native-asset treasury for ArenaX protocol revenue and operational releases.
contract Treasury is AccessControl, ReentrancyGuard {
    bytes32 public constant TREASURER_ROLE = keccak256("TREASURER_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");

    error ZeroAddress();
    error ZeroAmount();
    error ZeroReleaseId();
    error ReleaseAlreadyExecuted(bytes32 releaseId);
    error InsufficientNativeBalance(uint256 available, uint256 requested);

    mapping(bytes32 releaseId => bool executed) private _executedReleases;

    event NativeDeposited(address indexed sender, uint256 amount, bytes32 indexed reference);
    event NativeReleased(bytes32 indexed releaseId, address indexed recipient, uint256 amount);

    constructor(address admin, address guardian) {
        if (admin == address(0) || guardian == address(0)) revert ZeroAddress();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(TREASURER_ROLE, admin);
        _grantRole(GUARDIAN_ROLE, guardian);
    }

    receive() external payable {
        emit NativeDeposited(msg.sender, msg.value, bytes32(0));
    }

    function deposit(bytes32 reference) external payable {
        if (msg.value == 0) revert ZeroAmount();

        emit NativeDeposited(msg.sender, msg.value, reference);
    }

    function releaseNative(bytes32 releaseId, address payable recipient, uint256 amount)
        external
        onlyRole(TREASURER_ROLE)
        nonReentrant
    {
        if (releaseId == bytes32(0)) revert ZeroReleaseId();
        if (recipient == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (_executedReleases[releaseId]) revert ReleaseAlreadyExecuted(releaseId);
        if (address(this).balance < amount) revert InsufficientNativeBalance(address(this).balance, amount);

        _executedReleases[releaseId] = true;
        Address.sendValue(recipient, amount);

        emit NativeReleased(releaseId, recipient, amount);
    }

    function isReleaseExecuted(bytes32 releaseId) external view returns (bool) {
        return _executedReleases[releaseId];
    }
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {SimulatePoolProgressionBase} from "./SimulatePoolProgressionBase.s.sol";

/// @title BuyMany
/// @notice Script to perform many purchases
contract BuyMany is SimulatePoolProgressionBase {
    function run() external {
        _init();
        _reloadPurchaseNumber();
        _executePurchases(50);
    }
}


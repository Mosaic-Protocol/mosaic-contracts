// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {SimulatePoolProgressionBase} from "./SimulatePoolProgressionBase.s.sol";

/// @title SellMany
/// @notice Script to perform many sales
contract SellMany is SimulatePoolProgressionBase {
    function run() external {
        _init();
        _reloadPurchaseNumber();
        _executeSales(100);
    }
}


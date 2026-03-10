// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {SimulatePoolProgressionBase} from "./SimulatePoolProgressionBase.s.sol";
import {console} from "forge-std/console.sol";

/// @title SingleBuy
/// @notice Script to perform a single buy operation of 1,000,000 curve tokens
/// @dev Appends to existing CSV files without overwriting
contract SingleBuy is SimulatePoolProgressionBase {
    function run() external {
        _init();
        _reloadPurchaseNumber();
        _executePurchaseOfCurveAmount(1_000_000 * 1e18); // 1M - it's internally multiplied by 1e18
    }
}


// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {SimulatePoolProgressionBase} from "./SimulatePoolProgressionBase.s.sol";
import {console} from "forge-std/console.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";

/// @title SingleSell
/// @notice Script to perform a single sell operation of 1,000,000 curve tokens
/// @dev Appends to existing CSV files without overwriting
contract SingleSell is SimulatePoolProgressionBase {
    function run() external {
        console.log("\n========================================");
        console.log("Single Sell Operation");
        console.log("========================================\n");

        _init();
        _reloadPurchaseNumber();
        _executeSale(1_000_000 * 1e18); // 1M
    }
}


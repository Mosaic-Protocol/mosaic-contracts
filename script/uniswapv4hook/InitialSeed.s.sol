// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {SimulatePoolProgressionBase} from "./SimulatePoolProgressionBase.s.sol";
import {console} from "forge-std/console.sol";
import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";

/// @title InitialSeed
/// @notice Script to perform initial seeding of the pool and create CSV files
/// @dev Clears old CSV files, seeds the pool, and records initial state
contract InitialSeed is SimulatePoolProgressionBase {
    function run() external {
        console.log("\n========================================");
        console.log("Initial Seed");
        console.log("========================================\n");

        _init();
        _startInitialSeeding();
    }
}


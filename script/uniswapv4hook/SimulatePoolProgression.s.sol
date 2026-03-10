// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {SimulatePoolProgressionBase} from "./SimulatePoolProgressionBase.s.sol";
import {console} from "forge-std/console.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";

contract SimulatePoolProgression is SimulatePoolProgressionBase {
    function run() external {
        console.log("\n========================================");
        console.log("Pool Progression Simulation");
        console.log("========================================\n");

        _init();

        // CRITICAL: Seed initial slugs if not already seeded
        // Without initial liquidity, any swap will hit PriceLimitAlreadyExceeded
        _startInitialSeeding();

        _stopOnGraduation = true;

        bool shouldStop = _executePurchases(400);
        if (shouldStop) {
            return;
        }
        // shouldStop = _executeSales(300);
        // if (shouldStop) {
        //     return;
        // }
        // shouldStop = _executePurchases(500);
        // if (shouldStop) {
        //     return;
        // }
        // shouldStop = _executeSales(400);
        // if (shouldStop) {
        //     return;
        // }
        shouldStop = _executePurchases(900);

        // Print graduation range information
        _printGraduationRangeInfo();

        _stopOnGraduation = false;

        // shouldStop = _executePurchases(100);
        // if (shouldStop) {
        //     return;
        // }

        // shouldStop = _executeSales(50);
        // if (shouldStop) {
        //     return;
        // }

        // shouldStop = _executePurchases(100);
        // if (shouldStop) {
        //     return;
        // }

        console.log("\n========================================");
        console.log("Simulation Complete!");
        console.log("========================================");
    }
}

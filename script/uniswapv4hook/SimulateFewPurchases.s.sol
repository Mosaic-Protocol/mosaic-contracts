// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {SimulatePoolProgressionBase} from "./SimulatePoolProgressionBase.s.sol";
import {console} from "forge-std/console.sol";

contract SimulateFewPurchases is SimulatePoolProgressionBase {
    function run() external {
        _init();
        _startInitialSeeding();
        _executePurchases(10);
        console.log("Purchases executed");
    }
}


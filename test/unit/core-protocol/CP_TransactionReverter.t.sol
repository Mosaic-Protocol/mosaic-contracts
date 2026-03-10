// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// SuT
import {CP_TransactionReverter} from "@cp/CP_TransactionReverter.sol";

contract CP_TransactionReverterTest is Test {
    // SuT
    CP_TransactionReverter reverter;

    function setUp() public {
        reverter = new CP_TransactionReverter();
    }

    function testRevert(bytes memory data) public {
        vm.expectRevert(
            CP_TransactionReverter.MosaicReverter__ContractPaused.selector
        );

        (bool ok,) = address(reverter).call(data);
        ok;
    }
}

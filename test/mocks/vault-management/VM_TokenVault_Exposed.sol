// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {VM_TokenVault} from "@vm/VM_TokenVault.sol";

contract VM_TokenVault_Exposed is VM_TokenVault {
    function exposed_amountIsValid(uint amt_) external pure {
        _ensureAmountIsValid(amt_);
    }
}

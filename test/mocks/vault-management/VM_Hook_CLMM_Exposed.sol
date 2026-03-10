// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";

/**
 * @title VM_Hook_CLMM_Exposed
 * @dev Exposes internal functions of VM_Hook_CLMM for unit testing.
 */
contract VM_Hook_CLMM_Exposed is VM_Hook_CLMM {
    function exposed_requireAuthorizedLiquidityManagerDuringCurvePhase(address sender)
        external
        view
    {
        _requireAuthorizedLiquidityManagerDuringCurvePhase(sender);
    }
}

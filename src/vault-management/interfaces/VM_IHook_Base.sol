// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {
    ModifyLiquidityParams,
    SwapParams
} from "v4-core/types/PoolOperation.sol";
import {BeforeSwapDelta} from "v4-core/types/BeforeSwapDelta.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";

interface VM_IHook_Base is VM_IVaultManager, IHooks {
    function initPermittedCaller(address _permittedCaller) external;

    function permittedCaller() external view returns (address);

    /// @notice Get the treasury address for fee collection
    /// @dev Returns address(0) if fees are not configured
    function treasury() external view returns (address);
}

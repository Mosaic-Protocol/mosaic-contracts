// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {
    ModifyLiquidityParams,
    SwapParams
} from "v4-core/types/PoolOperation.sol";
import {BalanceDelta, toBalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {
    BeforeSwapDelta,
    toBeforeSwapDelta
} from "v4-core/types/BeforeSwapDelta.sol";

/**
 * @title VM_IHook_BaseMock
 * @dev Mock for VM_IHook_Base for unit testing VM_HookWrapper.
 *      Returns configurable values for beforeSwap and treasury.
 */
contract VM_IHook_BaseMock is VM_IHook_Base {
    address public override permittedCaller;
    address public treasuryAddress;
    int128 public beforeSwapSpecifiedDelta;
    int128 public beforeSwapUnspecifiedDelta;
    uint24 public beforeSwapFeeOverride;

    IERC20 private _token;

    function setTreasury(address treasury_) external {
        treasuryAddress = treasury_;
    }

    function setBeforeSwapDelta(
        int128 specified_,
        int128 unspecified_,
        uint24 feeOverride_
    ) external {
        beforeSwapSpecifiedDelta = specified_;
        beforeSwapUnspecifiedDelta = unspecified_;
        beforeSwapFeeOverride = feeOverride_;
    }

    function setToken(IERC20 token_) external {
        _token = token_;
    }

    function treasury() external view override returns (address) {
        return treasuryAddress;
    }

    function token() external view override returns (IERC20) {
        return _token;
    }

    function transferOrchestratorToken(address, uint) external override {}

    function initPermittedCaller(address _permittedCaller) external override {
        permittedCaller = _permittedCaller;
    }

    function beforeInitialize(address, PoolKey calldata, uint160)
        external
        pure
        override
        returns (bytes4)
    {
        return this.beforeInitialize.selector;
    }

    function afterInitialize(address, PoolKey calldata, uint160, int24)
        external
        pure
        override
        returns (bytes4)
    {
        return this.afterInitialize.selector;
    }

    function beforeAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        bytes calldata
    ) external pure override returns (bytes4) {
        return this.beforeAddLiquidity.selector;
    }

    function beforeRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        bytes calldata
    ) external pure override returns (bytes4) {
        return this.beforeRemoveLiquidity.selector;
    }

    function afterAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure override returns (bytes4, BalanceDelta) {
        return (this.afterAddLiquidity.selector, toBalanceDelta(0, 0));
    }

    function afterRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) external pure override returns (bytes4, BalanceDelta) {
        return (this.afterRemoveLiquidity.selector, toBalanceDelta(0, 0));
    }

    function beforeSwap(
        address,
        PoolKey calldata,
        SwapParams calldata,
        bytes calldata
    ) external view override returns (bytes4, BeforeSwapDelta, uint24) {
        return (
            this.beforeSwap.selector,
            toBeforeSwapDelta(
                beforeSwapSpecifiedDelta, beforeSwapUnspecifiedDelta
            ),
            beforeSwapFeeOverride
        );
    }

    function afterSwap(
        address,
        PoolKey calldata,
        SwapParams calldata,
        BalanceDelta,
        bytes calldata
    ) external pure override returns (bytes4, int128) {
        return (this.afterSwap.selector, 0);
    }

    function beforeDonate(
        address,
        PoolKey calldata,
        uint,
        uint,
        bytes calldata
    ) external pure override returns (bytes4) {
        return this.beforeDonate.selector;
    }

    function afterDonate(
        address,
        PoolKey calldata,
        uint,
        uint,
        bytes calldata
    ) external pure override returns (bytes4) {
        return this.afterDonate.selector;
    }
}

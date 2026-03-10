// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {
    ModifyLiquidityParams,
    SwapParams
} from "v4-core/types/PoolOperation.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {BeforeSwapDelta} from "v4-core/types/BeforeSwapDelta.sol";

abstract contract VM_Hook_Base is VM_IHook_Base {
    address public permittedCaller;

    /// @notice Thrown when the caller is not PoolManager
    error NotPermittedCaller();

    /// @notice Thrown when the permitted caller is invalid
    error InvalidPermittedCaller();

    /// @notice Thrown when the permitted caller is already set
    error PermittedCallerAlreadySet();

    /// @notice Only allow calls from the PoolManager contract
    modifier onlyPermittedCaller() {
        _onlyPermittedCaller();
        _;
    }

    function _onlyPermittedCaller() internal view {
        if (msg.sender != permittedCaller) revert NotPermittedCaller();
    }

    function initPermittedCaller(address _permittedCaller) public {
        if (_permittedCaller == address(0)) revert InvalidPermittedCaller();
        if (permittedCaller != address(0)) revert PermittedCallerAlreadySet();
        permittedCaller = _permittedCaller;
    }

    function getHookData(address user) public pure returns (bytes memory) {
        return abi.encode(user);
    }

    function beforeInitialize(
        address sender,
        PoolKey calldata key,
        uint160 sqrtPriceX96
    ) external onlyPermittedCaller returns (bytes4) {
        return _beforeInitialize(sender, key, sqrtPriceX96);
    }

    function _beforeInitialize(address, PoolKey calldata, uint160)
        internal
        virtual
        returns (bytes4)
    {
        return this.beforeInitialize.selector;
    }

    function afterInitialize(
        address sender,
        PoolKey calldata key,
        uint160 sqrtPriceX96,
        int24 tick
    ) external onlyPermittedCaller returns (bytes4) {
        return _afterInitialize(sender, key, sqrtPriceX96, tick);
    }

    function _afterInitialize(address, PoolKey calldata, uint160, int24)
        internal
        virtual
        returns (bytes4)
    {
        return this.afterInitialize.selector;
    }

    function beforeAddLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4) {
        return _beforeAddLiquidity(sender, key, params, hookData);
    }

    function _beforeAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        bytes calldata
    ) internal virtual returns (bytes4) {
        return this.beforeAddLiquidity.selector;
    }

    function beforeRemoveLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4) {
        return _beforeRemoveLiquidity(sender, key, params, hookData);
    }

    function _beforeRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        bytes calldata
    ) internal virtual returns (bytes4) {
        return this.beforeRemoveLiquidity.selector;
    }

    function afterAddLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        BalanceDelta delta,
        BalanceDelta feesAccrued,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4, BalanceDelta) {
        return
            _afterAddLiquidity(
                sender, key, params, delta, feesAccrued, hookData
            );
    }

    function _afterAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) internal virtual returns (bytes4, BalanceDelta) {
        return (this.afterAddLiquidity.selector, BalanceDelta.wrap(0));
    }

    function afterRemoveLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        BalanceDelta delta,
        BalanceDelta feesAccrued,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4, BalanceDelta) {
        return _afterRemoveLiquidity(
            sender, key, params, delta, feesAccrued, hookData
        );
    }

    function _afterRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) internal virtual returns (bytes4, BalanceDelta) {
        return (this.afterRemoveLiquidity.selector, BalanceDelta.wrap(0));
    }

    function beforeSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4, BeforeSwapDelta, uint24) {
        return _beforeSwap(sender, key, params, hookData);
    }

    function _beforeSwap(
        address,
        PoolKey calldata,
        SwapParams calldata,
        bytes calldata
    ) internal virtual returns (bytes4, BeforeSwapDelta, uint24) {
        return (this.beforeSwap.selector, BeforeSwapDelta.wrap(0), 0);
    }

    function afterSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4, int128) {
        return _afterSwap(sender, key, params, delta, hookData);
    }

    function _afterSwap(
        address,
        PoolKey calldata,
        SwapParams calldata,
        BalanceDelta,
        bytes calldata
    ) internal virtual returns (bytes4, int128) {
        return (this.afterSwap.selector, 0);
    }

    function beforeDonate(
        address sender,
        PoolKey calldata key,
        uint amount0,
        uint amount1,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4) {
        return _beforeDonate(sender, key, amount0, amount1, hookData);
    }

    function _beforeDonate(
        address,
        PoolKey calldata,
        uint,
        uint,
        bytes calldata
    ) internal virtual returns (bytes4) {
        return this.beforeDonate.selector;
    }

    function afterDonate(
        address sender,
        PoolKey calldata key,
        uint amount0,
        uint amount1,
        bytes calldata hookData
    ) external onlyPermittedCaller returns (bytes4) {
        return _afterDonate(sender, key, amount0, amount1, hookData);
    }

    function _afterDonate(address, PoolKey calldata, uint, uint, bytes calldata)
        internal
        virtual
        returns (bytes4)
    {
        return this.afterDonate.selector;
    }
}

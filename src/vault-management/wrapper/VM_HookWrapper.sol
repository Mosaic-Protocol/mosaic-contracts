// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {BeforeSwapDelta} from "v4-core/types/BeforeSwapDelta.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {VM_IHook_Base} from "@vm/interfaces/VM_IHook_Base.sol";
import {
    ERC2771Context
} from "openzeppelin-contracts/contracts/metatx/ERC2771Context.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {SwapParams} from "v4-core/types/PoolOperation.sol";
import {BeforeSwapDeltaLibrary} from "v4-core/types/BeforeSwapDelta.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    BeforeSwapDelta,
    toBeforeSwapDelta
} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";

contract VM_HookWrapper is IHooks, ERC2771Context {
    VM_IHook_Base public immutable hook;
    IPoolManager public immutable poolManager;

    // Accumulated fees per currency
    uint public accumulatedFees;

    /// @notice Thrown when the caller is not PoolManager
    error NotPoolManager();

    modifier onlyPoolManager() {
        if (msg.sender != address(poolManager)) revert NotPoolManager();
        _;
    }

    constructor(
        IPoolManager poolManager_,
        VM_IHook_Base hook_,
        address trustedForwarder_
    ) ERC2771Context(trustedForwarder_) {
        poolManager = poolManager_;
        hook = hook_;
    }

    function beforeInitialize(
        address sender,
        PoolKey calldata key,
        uint160 sqrtPriceX96
    ) external onlyPoolManager returns (bytes4) {
        return hook.beforeInitialize(sender, key, sqrtPriceX96);
    }

    function afterInitialize(
        address sender,
        PoolKey calldata key,
        uint160 sqrtPriceX96,
        int24 tick
    ) external onlyPoolManager returns (bytes4) {
        return hook.afterInitialize(sender, key, sqrtPriceX96, tick);
    }

    function beforeAddLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4) {
        return hook.beforeAddLiquidity(sender, key, params, hookData);
    }

    function beforeRemoveLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4) {
        return hook.beforeRemoveLiquidity(sender, key, params, hookData);
    }

    function afterAddLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        BalanceDelta delta,
        BalanceDelta feesAccrued,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4, BalanceDelta) {
        return hook.afterAddLiquidity(
            sender, key, params, delta, feesAccrued, hookData
        );
    }

    function afterRemoveLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        BalanceDelta delta,
        BalanceDelta feesAccrued,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4, BalanceDelta) {
        return hook.afterRemoveLiquidity(
            sender, key, params, delta, feesAccrued, hookData
        );
    }

    /// @notice Hook executed BEFORE swap
    /// @dev Calls the hook and, if the hook returns specifiedDelta > 0, performs take() and transfers to treasury
    ///      Fee collection behavior is OPTIONAL and fully controlled by the hook:
    ///      - If hook returns specifiedDelta = 0: wrapper just forwards the result (no fee collection)
    ///      - If hook returns specifiedDelta > 0: wrapper performs take() and transfers to treasury
    function beforeSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        bytes calldata hookData
    )
        external
        override
        onlyPoolManager
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        // Call the hook - the hook decides whether to charge fees or not
        (bytes4 selector, BeforeSwapDelta hookDelta, uint24 feeOverride) =
            hook.beforeSwap(sender, key, params, hookData);

        // Extract the specifiedDelta from the BeforeSwapDelta returned by the hook
        int128 specifiedDelta =
            BeforeSwapDeltaLibrary.getSpecifiedDelta(hookDelta);

        address targetTreasury = hook.treasury();

        // OPTIONAL behavior: only perform take() and transfer if hook indicates (specifiedDelta > 0)
        // If specifiedDelta = 0, the hook does not want to charge fees, so we just forward the result
        if (specifiedDelta > 0 && targetTreasury != address(0)) {
            uint feeAmount = uint(int(specifiedDelta));

            // Determine which is the input token (what the user is selling)
            Currency inputCurrency =
                params.zeroForOne ? key.currency0 : key.currency1;

            // Accumulate fee for accounting
            accumulatedFees += feeAmount;

            // Try to perform take() - may fail if PoolManager doesn't have sufficient balance
            // If it fails, we MUST return zero delta to avoid CurrencyNotSettled errors
            // This is normal for swaps where the fee exceeds available liquidity
            try poolManager.take(inputCurrency, address(this), feeAmount) {
                // Transfer fee to treasury immediately
                IERC20 feeToken = IERC20(Currency.unwrap(inputCurrency));
                uint wrapperBalance = feeToken.balanceOf(address(this));

                // Only transfer what we actually have
                if (wrapperBalance > 0 && targetTreasury != address(0)) {
                    uint amountToTransfer =
                        wrapperBalance < feeAmount ? wrapperBalance : feeAmount;

                    if (amountToTransfer > 0 && targetTreasury != address(0)) {
                        feeToken.transfer(targetTreasury, amountToTransfer);
                    }
                }

                // Return the BeforeSwapDelta from the hook (already balanced with take())
                return (selector, hookDelta, feeOverride);
            } catch {
                // take() failed - PoolManager doesn't have ERC20 balance yet (normal on first swap)
                // We don't return specifiedDelta to avoid CurrencyNotSettled()
                // Subsequent swaps will have balance in PoolManager and will be able to perform take()
                // Return zero delta - do not charge fees in this swap
                return (selector, toBeforeSwapDelta(0, 0), feeOverride);
            }
        }

        // Hook does not want to charge fees (specifiedDelta = 0) - just forward the result
        return (selector, hookDelta, feeOverride);
    }

    function afterSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4, int128) {
        return hook.afterSwap(sender, key, params, delta, hookData);
    }

    function beforeDonate(
        address sender,
        PoolKey calldata key,
        uint amount0,
        uint amount1,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4) {
        return hook.beforeDonate(sender, key, amount0, amount1, hookData);
    }

    function afterDonate(
        address sender,
        PoolKey calldata key,
        uint amount0,
        uint amount1,
        bytes calldata hookData
    ) external onlyPoolManager returns (bytes4) {
        return hook.afterDonate(sender, key, amount0, amount1, hookData);
    }
}

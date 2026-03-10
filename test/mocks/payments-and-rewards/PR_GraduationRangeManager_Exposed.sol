// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PR_GraduationRangeManager} from "@pr/PR_GraduationRangeManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId} from "v4-core/types/PoolId.sol";

/**
 * @title PR_GraduationRangeManager_Exposed
 * @dev Exposes internal functions of PR_GraduationRangeManager for unit testing.
 *      Overrides _getPoolSlot0 to allow injecting mock slot0 values in tests.
 */
contract PR_GraduationRangeManager_Exposed is PR_GraduationRangeManager {
    uint160 public mockSqrtPriceX96;
    int24 public mockCurrentTick;
    uint24 public mockProtocolFee;
    uint24 public mockLpFee;

    /// @dev When true, _transferCollateralTokensForSlug returns false to test collateral-fail branch.
    bool public forceCollateralTransferFail;

    function setForceCollateralTransferFail(bool value_) external {
        forceCollateralTransferFail = value_;
    }

    function setMockPoolSlot0(
        uint160 sqrtPriceX96_,
        int24 currentTick_,
        uint24 protocolFee_,
        uint24 lpFee_
    ) external {
        mockSqrtPriceX96 = sqrtPriceX96_;
        mockCurrentTick = currentTick_;
        mockProtocolFee = protocolFee_;
        mockLpFee = lpFee_;
    }

    function _getPoolSlot0(IPoolManager, PoolId)
        internal
        view
        override
        returns (
            uint160 sqrtPriceX96_,
            int24 tick_,
            uint24 protocolFee_,
            uint24 lpFee_
        )
    {
        return (mockSqrtPriceX96, mockCurrentTick, mockProtocolFee, mockLpFee);
    }

    function exposed_alignTickToSpacing(
        int24 tick_,
        PoolKey memory poolKeyParam_
    ) external pure returns (int24 alignedTick_) {
        return _alignTickToSpacing(tick_, poolKeyParam_);
    }

    function exposed_getAmountsForLiquidity(
        uint160 sqrtPriceX96_,
        uint160 sqrtPriceAX96_,
        uint160 sqrtPriceBX96_,
        uint128 liquidity_
    ) external pure returns (uint amount0_, uint amount1_) {
        return _getAmountsForLiquidity(
            sqrtPriceX96_, sqrtPriceAX96_, sqrtPriceBX96_, liquidity_
        );
    }

    function exposed_getAmount0ForLiquidityFromSqrtPrices(
        uint160 sqrtPriceAX96_,
        uint160 sqrtPriceBX96_,
        uint128 liquidity_
    ) external pure returns (uint amount0_) {
        return _getAmount0ForLiquidityFromSqrtPrices(
            sqrtPriceAX96_, sqrtPriceBX96_, liquidity_
        );
    }

    function exposed_getAmount1ForLiquidityFromSqrtPrices(
        uint160 sqrtPriceAX96_,
        uint160 sqrtPriceBX96_,
        uint128 liquidity_
    ) external pure returns (uint amount1_) {
        return _getAmount1ForLiquidityFromSqrtPrices(
            sqrtPriceAX96_, sqrtPriceBX96_, liquidity_
        );
    }

    function exposed_getTotalBalances(
        PR_IGraduationRangeManager.GraduationContext memory context_
    )
        external
        view
        returns (uint totalCurveBalance_, uint totalCollateralBalance_)
    {
        return _getTotalBalances(context_);
    }

    function exposed_calculateTicksAndPrices(
        PR_IGraduationRangeManager.GraduationContext memory context_
    )
        external
        view
        returns (PR_IGraduationRangeManager.GraduationTicksAndPrices memory)
    {
        return _calculateTicksAndPrices(context_);
    }

    function exposed_calculateGraduationLiquidity(
        PR_IGraduationRangeManager
                .GraduationTicksAndPrices memory ticksAndPrices_,
        uint hookCurveBalance_,
        uint hookCollateralBalance_,
        bool isToken0_
    )
        external
        pure
        returns (PR_IGraduationRangeManager
                    .GraduationLiquidityValues memory result_)
    {
        return _calculateGraduationLiquidity(
            ticksAndPrices_,
            hookCurveBalance_,
            hookCollateralBalance_,
            isToken0_
        );
    }

    function exposed_transferCurveTokensForSlug(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        uint curveTokenAmount_
    ) external returns (bool success_) {
        return _transferCurveTokensForSlug(context_, curveTokenAmount_);
    }

    function _transferCollateralTokensForSlug(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        uint collateralTokenAmount_
    ) internal override returns (bool success_) {
        if (forceCollateralTransferFail) return false;
        return super._transferCollateralTokensForSlug(
            context_, collateralTokenAmount_
        );
    }

    function exposed_transferCollateralTokensForSlug(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        uint collateralTokenAmount_
    ) external returns (bool success_) {
        return
            _transferCollateralTokensForSlug(context_, collateralTokenAmount_);
    }

    function exposed_createGraduationRange(
        PR_IGraduationRangeManager.GraduationContext memory context_,
        bool useWithoutUnlock_
    ) external returns (bool created_) {
        return _createGraduationRange(context_, useWithoutUnlock_);
    }

    function exposed_executeGraduationHandling(
        PR_IGraduationRangeManager.GraduationContext memory context_
    )
        external
        returns (PR_IGraduationRangeManager
                    .GraduationCheckResult memory result_)
    {
        return _executeGraduationHandling(context_);
    }
}

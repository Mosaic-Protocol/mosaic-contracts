// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PR_SlugCoverageManager} from "@pr/PR_SlugCoverageManager.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

/**
 * @title PR_SlugCoverageManager_Exposed
 * @dev Exposes internal functions of PR_SlugCoverageManager for unit testing.
 *      Overrides _getCurrentTick to allow injecting mock tick in tests, so
 *      maintainProactiveCoverage can be tested end-to-end without a real PoolManager.
 *      Also exposes _maintainUpperCoverageInternal and _maintainLowerCoverageInternal
 *      for direct testing of maintenance logic with pre-built context.
 */
contract PR_SlugCoverageManager_Exposed is PR_SlugCoverageManager {
    int24 public mockCurrentTick;

    /// @dev When true, _createNewSlug returns false after the first successful call (for testing break branch).
    bool public forceCreateNewSlugToFailAfterFirst;
    uint private _createNewSlugSuccessCount;

    /// @dev When true, _transferCurveTokensForSlug returns false (for testing _createNewSlug failure path).
    bool public forceTransferCurveToFail;

    function setMockCurrentTick(int24 currentTick_) external {
        mockCurrentTick = currentTick_;
    }

    function setForceCreateNewSlugToFailAfterFirst(bool value_) external {
        forceCreateNewSlugToFailAfterFirst = value_;
    }

    function setForceTransferCurveToFail(bool value_) external {
        forceTransferCurveToFail = value_;
    }

    function _transferCurveTokensForSlug(
        uint curveTokenAmount_,
        address curveTokenAddr_
    ) internal override returns (bool success_) {
        if (forceTransferCurveToFail) return false;
        return
            super._transferCurveTokensForSlug(
                curveTokenAmount_, curveTokenAddr_
            );
    }

    function _createNewSlug(
        int24 alignedLower_,
        int24 alignedUpper_,
        bool useWithoutUnlock_,
        InternalProactiveCoverageContext memory ctx_
    ) internal override returns (bool) {
        if (
            forceCreateNewSlugToFailAfterFirst && _createNewSlugSuccessCount > 0
        ) {
            return false;
        }
        bool success = super._createNewSlug(
            alignedLower_, alignedUpper_, useWithoutUnlock_, ctx_
        );
        if (success) _createNewSlugSuccessCount++;
        return success;
    }

    function _getCurrentTick(PoolKey memory, IPoolManager)
        internal
        view
        override
        returns (int24 currentTick_)
    {
        return mockCurrentTick;
    }

    function exposed_maintainUpperCoverageInternal(
        PR_ISlugCoverageManager.InternalProactiveCoverageContext memory ctx_,
        bool useWithoutUnlock_
    ) external {
        _maintainUpperCoverageInternal(ctx_, useWithoutUnlock_);
    }

    function exposed_maintainLowerCoverageInternal(
        PR_ISlugCoverageManager.InternalProactiveCoverageContext memory ctx_,
        bool useWithoutUnlock_
    ) external {
        _maintainLowerCoverageInternal(ctx_, useWithoutUnlock_);
    }

    function exposed_onlyNotFinished() external view {
        _onlyNotFinished();
    }

    function exposed_alignTickToSpacing(
        int24 tick_,
        PoolKey memory poolKeyParam_
    ) external pure returns (int24 alignedTick_) {
        return _alignTickToSpacing(tick_, poolKeyParam_);
    }

    function exposed_calculateLimitedSlugCount(
        uint24 slugsAhead_,
        uint24 gamma_,
        uint24 slugRangeWidth_
    ) external pure returns (uint24 count_) {
        return _calculateLimitedSlugCount(slugsAhead_, gamma_, slugRangeWidth_);
    }

    function exposed_calculateSlugIndex(
        int24 lowerTick_,
        int24 upperTick_,
        int24 startingTick_,
        uint24 slugRangeWidth_
    ) external pure returns (uint slugIndex_) {
        return _calculateSlugIndex(
            lowerTick_, upperTick_, startingTick_, slugRangeWidth_
        );
    }

    function exposed_getAmountsForLiquidity(
        int24 tickLower_,
        int24 tickUpper_,
        uint128 liquidity_,
        uint160 sqrtPriceX96_
    ) external pure returns (uint amount0_, uint amount1_) {
        return _getAmountsForLiquidity(
            tickLower_, tickUpper_, liquidity_, sqrtPriceX96_
        );
    }

    function exposed_getMostSlugsBehind(int24 currentTick_, uint24 maxCount_)
        external
        view
        returns (uint[] memory tokenIds_, uint count_)
    {
        return _getMostSlugsBehind(currentTick_, maxCount_);
    }

    function exposed_transferCurveTokensForSlug(
        uint curveTokenAmount_,
        address curveTokenAddr_
    ) external returns (bool success_) {
        return _transferCurveTokensForSlug(curveTokenAmount_, curveTokenAddr_);
    }

    function exposed_getCurrentTick(
        PoolKey memory poolKey_,
        IPoolManager poolManager_
    ) external view returns (int24 currentTick_) {
        return _getCurrentTick(poolKey_, poolManager_);
    }

    function exposed_mintPositionInternal(
        int24 alignedLower_,
        int24 alignedUpper_,
        PR_ISlugCoverageManager.SlugParams memory params_,
        bool useWithoutUnlock_
    ) external returns (uint tokenId_) {
        return _mintPositionInternal(
            alignedLower_, alignedUpper_, params_, useWithoutUnlock_
        );
    }
}

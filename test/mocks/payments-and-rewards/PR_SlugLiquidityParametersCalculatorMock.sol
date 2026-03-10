// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

/**
 * @title PR_SlugLiquidityParametersCalculatorMock
 * @dev Mock for PR_ISlugLiquidityParametersCalculator for unit testing PR_SlugCoverageManager.
 *      Returns fixed liquidity 1000.
 */
contract PR_SlugLiquidityParametersCalculatorMock {
    function calculateLiquidity(int24, int24, uint, uint, bool)
        external
        pure
        returns (uint128 calculatedLiquidity_)
    {
        return 1000;
    }
}

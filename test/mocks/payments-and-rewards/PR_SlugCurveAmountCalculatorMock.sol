// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

/**
 * @title PR_SlugCurveAmountCalculatorMock
 * @dev Mock for PR_ISlugCurveAmountCalculator for unit testing PR_SlugCoverageManager.
 *      Returns (slugIndex_ + 1) * 1e18 when totalSlugs_ > 0, else 0.
 */
contract PR_SlugCurveAmountCalculatorMock {
    function calculateQuadraticAmount(uint, uint slugIndex_, uint totalSlugs_)
        external
        pure
        returns (uint amount_)
    {
        if (totalSlugs_ == 0) return 0;
        return (slugIndex_ + 1) * 1e18;
    }
}

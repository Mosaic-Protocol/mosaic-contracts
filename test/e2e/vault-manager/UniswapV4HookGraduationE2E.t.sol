// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/console.sol";

import {
    UniswapV4HookPoolProgressionE2E
} from "./UniswapV4HookPoolProgressionE2E.t.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {PR_SlugCoverageManager} from "@pr/PR_SlugCoverageManager.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_ISlugCurveAmountCalculator
} from "@pr/interfaces/PR_ISlugCurveAmountCalculator.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";

/**
 * @title UniswapV4HookGraduationE2E
 * @notice E2E tests that reach graduation (totalTokensSold >= targetTokenSells) and verify graduation state and swaps after graduation.
 * @dev Uses a smaller maxSupply and targetGraduationPrice close to 1:1 so targetTokenSells is reachable with a moderate number of purchases.
 *      Same env/fork requirements as UniswapV4HookPoolProgressionE2E (RPC_URL, POOL_MANAGER_ADDRESS_V4, etc.).
 */
contract UniswapV4HookGraduationE2E is UniswapV4HookPoolProgressionE2E {
    /// @notice Max purchases to attempt before failing (avoids infinite loop if targetTokenSells is misconfigured).
    uint constant MAX_PURCHASES_TO_GRADUATION = 500;

    /// @notice Use small maxSupply and target price 1.2 so targetTokenSells is positive and reachable (1.00001 yields 0).
    function _getPoolProgressionConfig()
        internal
        view
        override
        returns (uint maxSupply, uint targetGraduationPrice)
    {
        maxSupply = 100 * 1e18;
        targetGraduationPrice = 1.2e18;
    }

    /**
     * @notice Run purchases until graduation, assert graduation state, then run one purchase and one sale after graduation.
     */
    function test_e2e_Graduation_ReachesGraduationAndSwapsAfter() public {
        _seedInitialSlugsIfNeeded();

        uint targetTokenSells =
            clmmHook.graduationRangeManager().graduationConfig().targetTokenSells;
        assertGt(targetTokenSells, 0, "targetTokenSells must be > 0");

        uint purchasePerSwap = 1e18;
        uint numPurchases = 0;
        uint consecutiveFailures = 0;
        while (
            !clmmHook.hasGraduated()
                && numPurchases < MAX_PURCHASES_TO_GRADUATION
        ) {
            (bool success,) =
                _executePurchaseOfCurveAmountWithMinOut(purchasePerSwap, 0);
            if (success) {
                numPurchases++;
                consecutiveFailures = 0;
            } else {
                consecutiveFailures++;
                if (consecutiveFailures >= 3) break;
            }
            vm.warp(block.timestamp + 1);
        }

        assertTrue(
            clmmHook.hasGraduated(),
            "Pool should have graduated after purchases"
        );
        assertLt(
            numPurchases,
            MAX_PURCHASES_TO_GRADUATION,
            "Graduation should be reached within max iterations"
        );

        PR_IGraduationRangeManager gradMgr = clmmHook.graduationRangeManager();
        assertGt(
            gradMgr.graduationRangeTokenId(),
            0,
            "Graduation range position should exist after graduation"
        );
        assertTrue(
            gradMgr.graduationRangeLower() != 0
                || gradMgr.graduationRangeUpper() != 0,
            "Graduation range ticks should be set"
        );

        (bool purchaseOk,) = _executePurchaseOfCurveAmountWithMinOut(1e18, 0);
        assertTrue(purchaseOk, "Purchase after graduation should succeed");

        uint curveBalance = clmmHook.token().balanceOf(swapUser);
        if (curveBalance >= 1e18) {
            (bool saleOk,) = _executeSaleWithError(1e18, 0);
            assertTrue(saleOk, "Sale after graduation should succeed");
        }
    }

    /**
     * @notice Asserts that the curve token amount per slug follows a quadratic curve: amounts decrease as slug index increases.
     * @dev    After seeding, expected amount for slug i is calculateQuadraticAmount(maxSupply, i, totalSlugs). The quadratic
     *         formula gives more tokens to earlier slugs (lower index), forming a decreasing curve.
     */
    function test_e2e_Graduation_TokenAmountsPerSlugFormDecreasingCurve()
        public
    {
        _seedInitialSlugsIfNeeded();

        PR_SlugCoverageManager coverageManager =
            PR_SlugCoverageManager(address(clmmHook.slugCoverageManager()));
        uint24 slugCount = coverageManager.getSlugCount();
        assertGt(slugCount, 1, "Need at least 2 slugs to assert curve shape");

        PR_ISlugCoverageManager.RebalancingConfig memory rebalCfg =
            coverageManager.rebalancingConfig();
        (, uint24 gamma) = clmmHook.tickGeometryConfig();
        uint totalSlugs = uint(gamma) / uint(rebalCfg.slugRangeWidth);
        assertGt(totalSlugs, 0, "totalSlugs must be > 0");

        uint maxSupply =
            clmmHook.slugCoverageManager().rebalancingConfig().maxSupply;
        PR_ISlugCurveAmountCalculator calculator =
            coverageManager.slugCurveAmountCalculator();

        uint amountPrev =
            calculator.calculateQuadraticAmount(maxSupply, 0, totalSlugs);
        assertGt(amountPrev, 0, "First slug amount must be > 0");

        for (uint24 i = 1; i < slugCount && i < totalSlugs; i++) {
            uint amountCur =
                calculator.calculateQuadraticAmount(maxSupply, i, totalSlugs);
            assertLt(
                amountCur,
                amountPrev,
                "Token amount per slug must decrease with slug index (quadratic curve)"
            );
            amountPrev = amountCur;
        }
    }

    /**
     * @notice Asserts that the purchase price (collateral per curve token) increases with each purchase, forming an increasing curve.
     * @dev    Runs a fixed number of purchases and records price after each; asserts strict monotonic increase.
     */
    function test_e2e_Graduation_PurchasePriceIncreasesWithEachPurchase()
        public
    {
        _seedInitialSlugsIfNeeded();

        uint numPurchases = 5;
        uint purchasePerSwap = 1e18;
        uint[] memory prices = new uint[](numPurchases + 1);

        (uint160 sqrtPriceX96,,,) =
            StateLibrary.getSlot0(IPoolManager(poolManagerAddr), poolId);
        prices[0] = _calculateCurveTokenPrice(sqrtPriceX96);
        assertGt(prices[0], 0, "Initial price must be > 0");

        for (uint i = 0; i < numPurchases; i++) {
            (bool success,) =
                _executePurchaseOfCurveAmountWithMinOut(purchasePerSwap, 0);
            if (!success) break;
            vm.warp(block.timestamp + 1);
            (sqrtPriceX96,,,) =
                StateLibrary.getSlot0(IPoolManager(poolManagerAddr), poolId);
            prices[i + 1] = _calculateCurveTokenPrice(sqrtPriceX96);
        }

        for (uint i = 0; i < numPurchases; i++) {
            if (prices[i + 1] == 0) break;
            assertGt(
                prices[i + 1],
                prices[i],
                "Purchase price must increase after each purchase (increasing curve)"
            );
        }
    }
}

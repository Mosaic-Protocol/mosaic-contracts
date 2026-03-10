// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {WF_HookClmm} from "@wf/WF_HookClmm.sol";

/**
 * @title WF_HookClmm unit tests (getTickAtPrice)
 *
 * Tests the price-to-tick logic in WF_HookClmm:
 * - getTickAtPrice: price (18 decimals) -> Uniswap tick (with tick spacing).
 */
contract WF_HookClmm_Test is Test {
    WF_HookClmm hookClmm;

    int24 constant TICK_SPACING = 60;

    function setUp() public {
        hookClmm = new WF_HookClmm();
    }

    //--------------------------------------------------------------------------
    // Tests: getTickAtPrice

    function testGetTickAtPrice_returnsZeroTickGivenPrice1e18AndIsToken0() public {
        int24 tick = hookClmm.getTickAtPrice(1e18, true, TICK_SPACING);
        assertEq(tick, 0, "1:1 price with isToken0 should yield tick 0 (aligned to spacing)");
    }

    function testGetTickAtPrice_returnsZeroTickGivenPrice1e18AndIsToken1() public {
        int24 tick = hookClmm.getTickAtPrice(1e18, false, TICK_SPACING);
        assertEq(tick, 0, "1:1 price with isToken1 should yield tick 0");
    }

    function testGetTickAtPrice_returnsHigherTickForHigherPriceGivenIsToken0() public {
        int24 tick1 = hookClmm.getTickAtPrice(1e18, true, TICK_SPACING);
        int24 tick12 = hookClmm.getTickAtPrice(1.2e18, true, TICK_SPACING);
        int24 tick2 = hookClmm.getTickAtPrice(2e18, true, TICK_SPACING);
        assertTrue(tick12 > tick1, "higher price => higher tick when isToken0");
        assertTrue(tick2 > tick12, "higher price => higher tick when isToken0");
    }

    function testGetTickAtPrice_returnsLowerTickForHigherPriceGivenIsToken1() public {
        int24 tick1 = hookClmm.getTickAtPrice(1e18, false, TICK_SPACING);
        int24 tick12 = hookClmm.getTickAtPrice(1.2e18, false, TICK_SPACING);
        assertTrue(tick12 < tick1, "higher price => lower tick when isToken1 (price = token0/token1)");
    }

    function testGetTickAtPrice_resultAlignedToTickSpacing() public {
        int24 tick = hookClmm.getTickAtPrice(1.5e18, true, TICK_SPACING);
        int24 remainder = tick % TICK_SPACING;
        assertEq(remainder, 0, "tick should be aligned to tick spacing");
    }
}
